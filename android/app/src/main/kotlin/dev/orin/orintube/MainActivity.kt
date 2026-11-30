package dev.orin.orintube

import android.app.NotificationManager
import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
import android.view.WindowManager
import android.util.Rational
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * Registers two bridges and nothing else. Everything else in Orin runs on the
 * Dart side; this file exists for the capabilities a Flutter app cannot ask for
 * on its own:
 *
 *  * [OrinExtractor] — the WebView player (poToken) and the SABR hand-off.
 *  * [PIP_CHANNEL]   — picture-in-picture, which is a window-manager call.
 *  * [OrinIconAlias] — launcher icon variants, which are component states.
 *  * [NETWORK_CHANNEL] — whether the current network is metered, which the
 *    download queue needs and Dart cannot ask for.
 *  * [PLAYBACK_CHANNEL] — background audio: it starts, updates and stops
 *    [OrinMediaSession], keeps the screen awake, and forwards the session's
 *    button presses back to Dart as command names.
 *
 * PiP has to survive configuration changes (the activity is recreated when the
 * user resizes the PiP window), which is why `configChanges` in the manifest
 * includes `screenSize|smallestScreenSize|screenLayout`.
 */
private const val NETWORK_CHANNEL = "dev.orin.orintube/network"
private const val PLAYBACK_CHANNEL = "dev.orin.orintube/playback"

class MainActivity : FlutterActivity() {

    private var extractor: OrinExtractor? = null

    /** The Dart call waiting on the permission dialog, if one is up. */
    private var notificationResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        val impl = OrinExtractor(applicationContext)
        extractor = impl

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OrinExtractor.METHOD_CHANNEL,
        ).setMethodCallHandler(impl)

        EventChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OrinExtractor.EVENT_CHANNEL,
        ).setStreamHandler(impl)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OrinIconAlias.CHANNEL,
        ).setMethodCallHandler(OrinIconAlias(applicationContext))

        // Metered-network reporting for the download queue. Active-network
        // capabilities are the only reliable answer: `isActiveNetworkMetered`
        // alone reports true for some VPNs that are not metered.
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            NETWORK_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isMetered" -> result.success(isMetered())
                else -> result.notImplemented()
            }
        }

        // Background audio. Dart sends state; the service sends commands back
        // through this same channel, so there is one place that knows both
        // directions.
        val playback = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PLAYBACK_CHANNEL,
        )
        OrinMediaSession.bridge = { command ->
            runOnUiThread { playback.invokeMethod("command", command) }
        }
        playback.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    OrinMediaSession.start(applicationContext) { putState(call) }
                    result.success(true)
                }
                "update" -> {
                    OrinMediaSession.update(applicationContext) { putState(call) }
                    result.success(true)
                }
                "stop" -> {
                    OrinMediaSession.stop(applicationContext)
                    result.success(true)
                }
                "setKeepAwake" -> {
                    val on = call.argument<Boolean>("on") == true
                    setKeepAwake(on)
                    result.success(true)
                }
                "canPostNotifications" -> result.success(notificationsAllowed())
                // Android 13 made the media card a runtime permission. Asking
                // is the only way to get it: the dialog can only come from an
                // activity, so the bridge is the only place it can live.
                "requestNotifications" -> requestNotifications(result)
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PIP_CHANNEL,
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isSupported" -> result.success(pipSupported())
                "enter" -> result.success(enterPip(call.argument<Int>("aspectWidth") ?: 16,
                                                   call.argument<Int>("aspectHeight") ?: 9))
                "exit" -> result.success(false) // leaving PiP is a system action
                else -> result.notImplemented()
            }
        }
    }

    /** Copies the Dart payload into the intent the service reads. */
    private fun android.content.Intent.putState(call: io.flutter.plugin.common.MethodCall) {
        putExtra("title", call.argument<String>("title") ?: "")
        putExtra("artist", call.argument<String>("artist") ?: "")
        putExtra("artwork", call.argument<String>("artwork") ?: "")
        putExtra("playing", call.argument<Boolean>("playing") ?: false)
        putExtra("canNext", call.argument<Boolean>("canNext") ?: false)
        putExtra("canPrevious", call.argument<Boolean>("canPrevious") ?: false)
        putExtra("position", (call.argument<Number>("position") ?: 0).toLong())
        putExtra("duration", (call.argument<Number>("duration") ?: 0).toLong())
    }

    /** Whether the media notification may be posted at all. */
    private fun notificationsAllowed(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) return true
        val manager = getSystemService(NotificationManager::class.java)
        return manager?.areNotificationsEnabled() == true &&
            checkSelfPermission(android.Manifest.permission.POST_NOTIFICATIONS) ==
            PackageManager.PERMISSION_GRANTED
    }

    /**
     * Asks for the notification permission, once, and answers when the dialog
     * is closed.
     *
     * A denial is not an error: playback keeps working and the card simply does
     * not appear (the service still runs, which is what keeps audio alive). The
     * result is the *current* answer, so a Dart caller can decide whether to
     * mention it — never whether to play.
     */
    private fun requestNotifications(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            notificationsAllowed()
        ) {
            result.success(true)
            return
        }
        // A second call while the dialog is up would leak the first result.
        if (notificationResult != null) {
            result.success(false)
            return
        }
        notificationResult = result
        try {
            requestPermissions(arrayOf(android.Manifest.permission.POST_NOTIFICATIONS),
                               POST_NOTIFICATIONS_REQUEST)
        } catch (e: Exception) {
            notificationResult = null
            result.success(false)
        }
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != POST_NOTIFICATIONS_REQUEST) return
        val pending = notificationResult ?: return
        notificationResult = null
        pending.success(
            grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
        )
    }

    /**
     * Keep the screen on while a video is playing.
     *
     * This has to be a window flag rather than a wakelock: a wakelock keeps the
     * *CPU* awake, the flag keeps the *screen* on, and a video you have to touch
     * every thirty seconds is the bug this fixes.
     */
    private fun setKeepAwake(on: Boolean) {
        runOnUiThread {
            if (on) {
                window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
                window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
        }
    }

    private fun isMetered(): Boolean = try {
        val cm = getSystemService(ConnectivityManager::class.java)
        val caps = cm?.getNetworkCapabilities(cm.activeNetwork)
        when {
            caps == null -> false
            caps.hasCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED) -> false
            else -> true
        }
    } catch (_: Exception) {
        // Never block a download because the network could not be classified.
        false
    }

    private fun pipSupported(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

    private fun enterPip(aspectWidth: Int, aspectHeight: Int): Boolean {
        if (!pipSupported()) return false
        return try {
            val params = PictureInPictureParams.Builder()
                .setAspectRatio(Rational(aspectWidth, aspectHeight))
                .build()
            enterPictureInPictureMode(params)
        } catch (e: IllegalStateException) {
            false
        }
    }

    override fun onDestroy() {
        extractor?.dispose()
        extractor = null
        super.onDestroy()
    }

    companion object {
        const val PIP_CHANNEL = "tube.orin/window"
        private const val POST_NOTIFICATIONS_REQUEST = 41
    }
}
