package dev.orin.orintube

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.ServiceInfo
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioManager
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

/**
 * Background audio for Orin: one foreground service, one [MediaSession].
 *
 * The audio itself keeps playing in Dart — this file is the part Android will
 * not let Dart do: a foreground service so the process is not killed when the
 * screen locks, a media session so the lock screen and notification get working
 * transport buttons, audio focus so a call or a notification is handled by the
 * platform's rules instead of by luck, and the "headphones were unplugged" pause
 * that every music app has and every video app forgets.
 *
 * Division of labour, because it is the thing that gets confused:
 *
 *  * **Dart owns playback.** Every button press here is forwarded to Dart
 *    through [bridge] as a plain command name; Dart calls the player and reports
 *    the new state back. Nothing in this file seeks, plays or pauses anything.
 *  * **Kotlin owns the system.** Focus changes, becoming-noisy, hardware keys and
 *    the notification live here, because they are system events.
 *
 * Written without androidx.media: the platform `MediaSession` has been in Android
 * since 21 and does everything this needs, and a media-compat dependency in a
 * Flutter app is one more thing that can fail to resolve at build time.
 */
class OrinMediaSession : Service() {

    private var session: MediaSession? = null
    private var audioManager: AudioManager? = null
    private var focusRequest: AudioFocusRequest? = null

    /**
     * Holds the CPU awake while something is playing.
     *
     * Android does not keep a partial wake lock for a foreground service by
     * itself: the service keeps the *process* alive, the audio keeps playing
     * while the screen is on, and the moment the screen locks the decoder can be
     * starved and the stream dies in the middle of a video. Media3 does this for
     * ExoPlayer through `setWakeMode`; libmpv has no such call, so the lock is
     * ours to hold — partial, because the screen is off anyway, and released the
     * instant playback pauses so a paused app is not a battery drain.
     */
    private var wakeLock: PowerManager.WakeLock? = null

    /** True when the current focus loss was transient: focus back means resume. */
    private var resumeOnFocusGain = false

    private var playing = false
    private var canNext = false
    private var canPrevious = false
    private var positionMs = 0L
    private var durationMs = 0L
    private var title = ""
    private var artist = ""
    private var artworkUrl: String? = null
    private var artwork: Bitmap? = null
    private val artworkExecutor = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())

    /** Pauses when headphones are unplugged or a Bluetooth device walks away. */
    private val noisy = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY) {
                send("pause")
            }
        }
    }

    private val focusListener = AudioManager.OnAudioFocusChangeListener { change ->
        when (change) {
            AudioManager.AUDIOFOCUS_LOSS -> {
                resumeOnFocusGain = false
                send("pause")
            }
            // A transient loss is a call, a navigation prompt, a voice message.
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT -> {
                if (playing) {
                    resumeOnFocusGain = true
                    send("pause")
                }
            }
            // A notification. Ducking is the platform asking politely; pausing
            // would be an over-reaction and skipping the duck is rude.
            AudioManager.AUDIOFOCUS_LOSS_TRANSIENT_CAN_DUCK -> send("duck")
            AudioManager.AUDIOFOCUS_GAIN -> {
                if (resumeOnFocusGain) {
                    resumeOnFocusGain = false
                    send("play")
                } else {
                    send("unduck")
                }
            }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onCreate() {
        super.onCreate()
        instance = this
        audioManager = getSystemService(AudioManager::class.java)
        val media = MediaSession(this, "OrinTube").apply {
            setFlags(
                MediaSession.FLAG_HANDLES_MEDIA_BUTTONS or
                    MediaSession.FLAG_HANDLES_TRANSPORT_CONTROLS,
            )
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = send("play")
                override fun onPause() = send("pause")
                override fun onStop() = send("stop")
                override fun onSkipToNext() = send("next")
                override fun onSkipToPrevious() = send("previous")
                override fun onSeekTo(pos: Long) = send("seek:$pos")
            })
            isActive = true
        }
        session = media
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY -> send("play")
            ACTION_PAUSE -> send("pause")
            ACTION_NEXT -> send("next")
            ACTION_PREVIOUS -> send("previous")
            ACTION_STOP -> send("stop")
            Intent.ACTION_MEDIA_BUTTON -> {
                // Hardware and headset keys, when the session is not the one the
                // system hands them to.
                intent.getParcelableExtra<android.view.KeyEvent>(Intent.EXTRA_KEY_EVENT)
                    ?.let { event ->
                        if (event.action == android.view.KeyEvent.ACTION_DOWN) {
                            when (event.keyCode) {
                                android.view.KeyEvent.KEYCODE_MEDIA_PLAY -> send("play")
                                android.view.KeyEvent.KEYCODE_MEDIA_PAUSE -> send("pause")
                                android.view.KeyEvent.KEYCODE_MEDIA_PLAY_PAUSE -> send("toggle")
                                android.view.KeyEvent.KEYCODE_MEDIA_NEXT -> send("next")
                                android.view.KeyEvent.KEYCODE_MEDIA_PREVIOUS -> send("previous")
                            }
                        }
                    }
            }
            ACTION_UPDATE -> applyState(intent)
            ACTION_START -> {
                applyState(intent)
                registerNoisy()
                requestFocus()
                startInForeground()
            }
        }
        // STICKY: if the process is killed while the notification is up, coming
        // back should not leave a dead session behind.
        return START_STICKY
    }

    override fun onDestroy() {
        session?.isActive = false
        session?.release()
        session = null
        try {
            unregisterReceiver(noisy)
        } catch (_: IllegalArgumentException) {
            // Never registered: fine.
        }
        abandonFocus()
        wakeLock?.takeIf { it.isHeld }?.release()
        wakeLock = null
        if (instance === this) instance = null
        super.onDestroy()
    }

    // ── state pushed from Dart ──────────────────────────────────────────────

    private fun applyState(intent: Intent) {
        title = intent.getStringExtra("title") ?: title
        artist = intent.getStringExtra("artist") ?: artist
        positionMs = intent.getLongExtra("position", positionMs)
        durationMs = intent.getLongExtra("duration", durationMs)
        canNext = intent.getBooleanExtra("canNext", canNext)
        canPrevious = intent.getBooleanExtra("canPrevious", canPrevious)
        val wasPlaying = playing
        playing = intent.getBooleanExtra("playing", playing)
        val url = intent.getStringExtra("artwork")
        if (url != null && url != artworkUrl) {
            artworkUrl = url
            loadArtwork(url)
        }
        if (playing && !wasPlaying) {
            requestFocus()
            startInForeground()
        }
        publish()
    }

    /** Acquires the partial wake lock while playing, releases it otherwise. */
    private fun syncWakeLock() {
        val power = getSystemService(PowerManager::class.java) ?: return
        if (!playing) {
            wakeLock?.takeIf { it.isHeld }?.release()
            return
        }
        val lock = wakeLock ?: power.newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK,
            "OrinTube:playback",
        ).apply {
            setReferenceCounted(false)
            wakeLock = this
        }
        if (!lock.isHeld) lock.acquire(MAX_WAKE_LOCK_MS)
    }

    private fun publish() {
        val media = session ?: return
        syncWakeLock()
        media.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, artist)
                .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs)
                .putBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART, artwork)
                .putBitmap(MediaMetadata.METADATA_KEY_ART, artwork)
                .build(),
        )
        var actions = PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or
            PlaybackState.ACTION_PLAY_PAUSE or PlaybackState.ACTION_STOP or
            PlaybackState.ACTION_SEEK_TO
        if (canNext) actions = actions or PlaybackState.ACTION_SKIP_TO_NEXT
        if (canPrevious) actions = actions or PlaybackState.ACTION_SKIP_TO_PREVIOUS
        media.setPlaybackState(
            PlaybackState.Builder()
                .setActions(actions.toLong())
                .setState(
                    if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    positionMs,
                    if (playing) 1f else 0f,
                )
                .build(),
        )
        val manager = getSystemService(NotificationManager::class.java)
        manager?.notify(NOTIFICATION_ID, buildNotification())
    }

    // ── notification ────────────────────────────────────────────────────────

    private fun createChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            "Playback",
            NotificationManager.IMPORTANCE_LOW, // no sound, no heads-up
        ).apply {
            description = "The video or audio playing in Orin"
            setShowBadge(false)
        }
        getSystemService(NotificationManager::class.java)?.createNotificationChannel(channel)
    }

    private fun startInForeground() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun buildNotification(): Notification {
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        // Transport buttons, built as a list rather than three fixed slots: a
        // `Notification.Action` has no enabled flag, so an unavailable neighbour
        // is left out (the lock screen dims it instead, from the PlaybackState
        // action bits that publish() sets), and setShowActionsInCompactView is
        // then given indices that exist — passing (0, 1, 2) unconditionally is
        // how the compact view ends up pointing at actions that are not there.
        val actions = mutableListOf<Notification.Action>()
        if (canPrevious) {
            actions += action(android.R.drawable.ic_media_previous, "Previous", ACTION_PREVIOUS)
        }
        actions += action(
            if (playing) android.R.drawable.ic_media_pause else android.R.drawable.ic_media_play,
            if (playing) "Pause" else "Play",
            if (playing) ACTION_PAUSE else ACTION_PLAY,
        )
        if (canNext) {
            actions += action(android.R.drawable.ic_media_next, "Next", ACTION_NEXT)
        }
        val style = Notification.MediaStyle()
        session?.sessionToken?.let { style.setMediaSession(it) }
        if (actions.isNotEmpty()) {
            style.setShowActionsInCompactView(*actions.indices.toList().toIntArray())
        }

        builder
            // A dedicated status icon, not the launcher one: a small icon is
            // drawn as a white silhouette, and the launcher icon is a coloured
            // disc, so it lands in the status bar as a featureless blob.
            // `tool/make_icons.py` builds this from the same master.
            .setSmallIcon(R.drawable.ic_stat_orin)
            .setContentTitle(title.ifEmpty { "Orin Tube" })
            .setContentText(artist)
            .setLargeIcon(artwork)
            .setContentIntent(openApp())
            .setOngoing(playing)
            .setOnlyAlertOnce(true)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setStyle(style)
        actions.forEach { builder.addAction(it) }
        return builder.build()
    }

    /**
     * One transport button.
     *
     * No `setSemanticAction` here, on purpose. That API takes the *messaging*
     * semantics — `SEMANTIC_ACTION_REPLY`, `_MARK_AS_READ`, `_DELETE`, `_MUTE`,
     * `_CALL` — and nothing else; there is no play, pause or skip semantic
     * action at any API level. Writing one is what broke the first Android build
     * of this file (`0.1.0+27`, `unresolved reference 'SEMANTIC_ACTION_PLAY'`).
     * Media transport semantics come from the session's PlaybackState, which
     * `publish()` already sets, so leaving this out is the correct choice and not
     * merely a legal one.
     */
    private fun action(icon: Int, title: String, actionName: String): Notification.Action {
        val intent = Intent(this, OrinMediaSession::class.java).setAction(actionName)
        val pending = PendingIntent.getService(
            this,
            actionName.hashCode(),
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        return Notification.Action.Builder(icon, title, pending).build()
    }

    private fun openApp(): PendingIntent {
        val launch = packageManager.getLaunchIntentForPackage(packageName)
            ?: Intent(this, MainActivity::class.java)
        launch.flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        return PendingIntent.getActivity(
            this,
            0,
            launch,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    // ── artwork ─────────────────────────────────────────────────────────────

    private fun loadArtwork(url: String) {
        if (url.isEmpty()) return
        artworkExecutor.execute {
            val bitmap = try {
                val connection = (URL(url).openConnection() as HttpURLConnection).apply {
                    connectTimeout = 8_000
                    readTimeout = 8_000
                }
                connection.inputStream.use { BitmapFactory.decodeStream(it) }
            } catch (_: Exception) {
                // No artwork is a cosmetic loss, never a playback failure.
                null
            }
            if (bitmap != null) {
                artwork = bitmap
                main.post { publish() }
            }
        }
    }

    // ── focus ───────────────────────────────────────────────────────────────

    private fun requestFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val request = focusRequest ?: AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN)
                .setAudioAttributes(
                    AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_MEDIA)
                        .setContentType(AudioAttributes.CONTENT_TYPE_MOVIE)
                        .build(),
                )
                .setOnAudioFocusChangeListener(focusListener)
                .setWillPauseWhenDucked(false)
                .build()
                .also { focusRequest = it }
            am.requestAudioFocus(request)
        } else {
            @Suppress("DEPRECATION")
            am.requestAudioFocus(
                focusListener,
                AudioManager.STREAM_MUSIC,
                AudioManager.AUDIOFOCUS_GAIN,
            )
        }
    }

    private fun abandonFocus() {
        val am = audioManager ?: return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            focusRequest?.let { am.abandonAudioFocusRequest(it) }
        } else {
            @Suppress("DEPRECATION")
            am.abandonAudioFocus(focusListener)
        }
    }

    private fun registerNoisy() {
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(noisy, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("UnspecifiedRegisterReceiverFlag")
            registerReceiver(noisy, filter)
        }
    }

    /** Every system event leaves here as one command name for Dart. */
    private fun send(command: String) {
        bridge?.invoke(command)
    }

    companion object {
        /**
         * A hard ceiling on the wake lock — six hours.
         *
         * `newWakeLock(...).acquire()` without a timeout is the classic Android
         * battery bug: a crash between acquire and release leaves the CPU pinned
         * until the user reboots. Six hours is longer than any video this app
         * will play, and a timeout costs nothing.
         */
        const val MAX_WAKE_LOCK_MS = 6L * 60 * 60 * 1000

        const val CHANNEL_ID = "orin.playback"
        const val NOTIFICATION_ID = 0x0F11

        const val ACTION_START = "dev.orin.orintube.START"
        const val ACTION_UPDATE = "dev.orin.orintube.UPDATE"
        const val ACTION_PLAY = "dev.orin.orintube.PLAY"
        const val ACTION_PAUSE = "dev.orin.orintube.PAUSE"
        const val ACTION_NEXT = "dev.orin.orintube.NEXT"
        const val ACTION_PREVIOUS = "dev.orin.orintube.PREVIOUS"
        const val ACTION_STOP = "dev.orin.orintube.STOP"

        /** Set by [MainActivity]: forwards a command name to the Dart side. */
        @Volatile
        var bridge: ((String) -> Unit)? = null

        @Volatile
        var instance: OrinMediaSession? = null

        fun start(context: Context, extras: Intent.() -> Unit) {
            val intent = Intent(context, OrinMediaSession::class.java)
                .setAction(ACTION_START)
                .apply(extras)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        }

        fun update(context: Context, extras: Intent.() -> Unit) {
            // No service means nothing is playing: starting one to say so would
            // put an empty notification in the shade.
            if (instance == null) return
            val intent = Intent(context, OrinMediaSession::class.java)
                .setAction(ACTION_UPDATE)
                .apply(extras)
            context.startService(intent)
        }

        fun stop(context: Context) {
            context.stopService(Intent(context, OrinMediaSession::class.java))
        }
    }
}
