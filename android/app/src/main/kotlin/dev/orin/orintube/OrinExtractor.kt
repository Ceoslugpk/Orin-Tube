package dev.orin.orintube

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.JavascriptInterface
import android.webkit.WebResourceRequest
import android.webkit.WebView
import android.webkit.WebViewClient
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.util.concurrent.atomic.AtomicBoolean

/**
 * The Android half of `ExtractorBridge`.
 *
 * Responsibilities, in order of importance:
 *
 *  1. **webviewPlayer** — post `/youtubei/v1/player` from inside a real YouTube
 *     page session. WEB and MWEB playback are poToken-gated (see
 *     docs/CONTENT_PIPELINE.md §3); the token is produced by a BotGuard
 *     challenge that only runs in a browser environment, so the honest way to
 *     get one is to let the page make the request itself rather than to fake it.
 *     The JSON comes back untouched and Dart parses it with the same code that
 *     handles the ANDROID_VR response.
 *
 *  2. **sabrDownload** — the UMP/SABR path used when YouTube answers with
 *     `serverAbrStreamingUrl` and no direct URLs. This is deliberately a
 *     *binding*, not a reimplementation: LibreTube's `SabrDownloadProvider.kt`
 *     already implements the frame protocol (MediaHeader / Media / MediaEnd,
 *     buffered ranges, next-request policy) and guessing the protobuf schema
 *     would fail silently. Drop that class in and it plugs in here; until then
 *     the method answers with a typed "unsupported" so the Dart side can tell
 *     the user *why* rather than hanging.
 */
class OrinExtractor(private val context: Context) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    companion object {
        const val METHOD_CHANNEL = "tube.orin/extractor"
        const val EVENT_CHANNEL = "tube.orin/extractor/downloads"

        private const val PLAYER_PATH = "https://www.youtube.com/youtubei/v1/player?prettyPrint=false"
    }

    private val main = Handler(Looper.getMainLooper())
    private var webView: WebView? = null
    private var pending: MethodChannel.Result? = null
    private var pendingId: String? = null
    private val consumed = AtomicBoolean(false)
    private var events: EventChannel.EventSink? = null

    /** Cached BotGuard minting session; see [OrinPoToken]. */
    private var poTokens: OrinPoToken? = null

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "available" -> result.success(true)
            "webviewPlayer" -> {
                val videoId = call.argument<String>("videoId")
                if (videoId.isNullOrEmpty()) {
                    result.error("bad_args", "videoId is required", null)
                    return
                }
                requestPlayerThroughWebView(videoId, result)
            }
            "poToken" -> {
                // `identifier` is either a video id (player token) or a visitor
                // id (streaming token); both are minted the same way.
                val identifier = call.argument<String>("identifier")
                    ?: call.argument<String>("videoId")
                if (identifier.isNullOrEmpty()) {
                    result.error("bad_args", "identifier is required", null)
                    return
                }
                requestPoToken(identifier, result)
            }
            "sabrDownload" -> {
                // Binding point for LibreTube's SabrDownloadProvider. Keeping the
                // contract explicit beats pretending to work: the Dart side shows
                // "this video needs the SABR path" instead of a stuck spinner.
                result.error(
                    "sabr_unavailable",
                    "SABR/UMP downloader not bound yet. Port LibreTube's " +
                        "SabrDownloadProvider into dev.orin.orintube.sabr and " +
                        "delegate from here; the method contract is already fixed.",
                    null,
                )
            }
            "sabrCancel" -> result.success(null)
            else -> result.notImplemented()
        }
    }

    // ─────────────────────────────────────────────────────────────── poToken ──

    /**
     * Runs BotGuard and mints a streaming poToken for [videoId].
     *
     * The generator is kept between calls because loading BotGuard costs a few
     * seconds and its integrity token lasts hours; it is dropped as soon as it
     * reports itself dead so the next call starts clean.
     */
    private fun requestPoToken(identifier: String, result: MethodChannel.Result) {
        val generator = poTokens?.takeIf { !it.isDead }
            ?: OrinPoToken(context).also { poTokens = it }
        val answered = AtomicBoolean(false)
        main.postDelayed({
            if (answered.compareAndSet(false, true)) {
                result.error("timeout", "BotGuard did not mint a token in 45s", null)
            }
        }, 45_000)
        generator.mint(identifier) { token, error ->
            if (!answered.compareAndSet(false, true)) return@mint
            if (token != null) {
                result.success(token)
            } else {
                if (generator.isDead) poTokens = null
                result.error("mint_failed", error ?: "no token", null)
            }
        }
    }

    @SuppressLint("SetJavaScriptEnabled")
    private fun requestPlayerThroughWebView(videoId: String, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("busy", "another player request is in flight", null)
            return
        }
        pending = result
        pendingId = videoId
        consumed.set(false)

        main.post {
            val view = webView ?: createWebView().also { webView = it }
            // The embed page is a real watch session: it ships the same
            // INNERTUBE_CONTEXT and attestation the full watch page gets, with a
            // fraction of the payload.
            view.loadUrl("https://www.youtube.com/embed/$videoId?autoplay=0")
        }

        // A WebView that never finishes must not wedge the UI thread.
        main.postDelayed({
            if (pendingId == videoId && !consumed.get()) {
                finish(null, "timeout", "WebView player request timed out")
            }
        }, 20_000)
    }

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun createWebView(): WebView {
        val view = WebView(context)
        view.settings.apply {
            javaScriptEnabled = true
            domStorageEnabled = true
            mediaPlaybackRequiresUserGesture = false
            userAgentString =
                "Mozilla/5.0 (Linux; Android 13; Pixel 7) AppleWebKit/537.36 " +
                    "(KHTML, like Gecko) Chrome/131.0.0.0 Mobile Safari/537.36"
        }
        view.addJavascriptInterface(Bridge(), "OrinBridge")
        view.webViewClient = object : WebViewClient() {
            override fun onPageFinished(v: WebView, url: String?) {
                super.onPageFinished(v, url)
                v.evaluateJavascript(Js.PLAYER_FETCH_JS, null)
            }

            override fun shouldOverrideUrlLoading(
                v: WebView,
                request: WebResourceRequest,
            ): Boolean = false
        }
        return view
    }

    /** Receives the JSON string the page posts back. */
    inner class Bridge {
        @JavascriptInterface
        fun postPlayerJson(json: String) {
            if (consumed.compareAndSet(false, true)) {
                main.post { finish(json, null, null) }
            }
        }

        @JavascriptInterface
        fun postError(message: String) {
            if (consumed.compareAndSet(false, true)) {
                main.post { finish(null, "webview_error", message) }
            }
        }
    }

    private fun finish(payload: String?, code: String?, message: String?) {
        val result = pending ?: return
        pending = null
        pendingId = null
        if (payload != null) {
            result.success(payload)
        } else {
            result.error(code ?: "unknown", message ?: "no payload", null)
        }
    }

    // ────────────────────────────────────────────────────────────── downloads ──

    override fun onListen(arguments: Any?, sink: EventChannel.EventSink?) {
        events = sink
    }

    override fun onCancel(arguments: Any?) {
        events = null
    }

    internal fun emit(event: Map<String, Any?>) {
        main.post { events?.success(event) }
    }

    fun dispose() {
        poTokens?.close()
        poTokens = null
        webView?.destroy()
        webView = null
        pending = null
        events = null
    }

    /**
     * Not a second `companion object` — Kotlin allows exactly one of those, and
     * the one above owns the channel names. A nested object keeps the JS payload
     * at the bottom of the class where it reads best.
     */
    private object Js {
        /**
         * Runs *inside* the YouTube page. It reuses the page's own
         * `ytcfg.get('INNERTUBE_CONTEXT')` and visitor data, so the request is
         * indistinguishable from one the page itself would make — which is the
         * whole point: the attestation YouTube expects is already attached.
         */
        val PLAYER_FETCH_JS = """
        (function () {
          // ytcfg is installed by the page itself, but the exact moment varies
          // with network and with which embed variant answered; polling for it
          // for ~6 s is far cheaper than failing the whole request.
          var tries = 0;
          function attempt() {
            try {
              var cfg = window.ytcfg;
              var ctx = cfg && cfg.get ? cfg.get('INNERTUBE_CONTEXT') : null;
              var key = cfg && cfg.get ? cfg.get('INNERTUBE_API_KEY') : null;
              if (!ctx || !key) {
                if (++tries > 24) { OrinBridge.postError('no ytcfg on page'); return; }
                setTimeout(attempt, 250);
                return;
              }
              var path = location.pathname.split('/').filter(Boolean);
              var body = {
                context: ctx,
                videoId: window.__orinVideoId || path[path.length - 1],
                contentCheckOk: true,
                racyCheckOk: true,
                playbackContext: {
                  contentPlaybackContext: { html5Preference: 'HTML5_PREF_WANTS' }
                }
              };
              fetch('/youtubei/v1/player?key=' + key + '&prettyPrint=false', {
                method: 'POST',
                headers: { 'Content-Type': 'application/json' },
                body: JSON.stringify(body),
                credentials: 'include'
              })
                .then(function (r) { return r.text(); })
                .then(function (t) { OrinBridge.postPlayerJson(t); })
                .catch(function (e) { OrinBridge.postError(String(e)); });
            } catch (e) {
              OrinBridge.postError(String(e));
            }
          }
          attempt();
        })();
        """.trimIndent()
    }
}
