package dev.orin.orintube

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.util.Base64
import android.util.Log
import android.webkit.JavascriptInterface
import android.webkit.WebView
import org.json.JSONArray
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL

/**
 * Mints poTokens with BotGuard inside a WebView.
 *
 * Why this exists: for a growing share of videos — most label/music uploads, and
 * anything YouTube feels like checking — a logged-out player request answers
 * `LOGIN_REQUIRED · "Sign in to confirm you're not a bot"`. No client in the
 * ladder escapes that with headers alone and no set of client identities does
 * either (every one of IOS, ANDROID, WEB, MWEB, TVHTML5 answers the same way).
 * The request has to carry a poToken, and a poToken is only produced by running
 * Google's BotGuard program in a real JavaScript environment. Android has one,
 * so Orin runs it there.
 *
 * The flow is LibreTube's (`PoTokenWebView.kt`), ported without its coroutine or
 * Retrofit dependencies so it stays readable next to the extractor:
 *
 *   1. load `po_token.html` (the BotGuard glue) into a WebView with no network
 *      access of its own,
 *   2. POST `api/jnn/v1/Create` → challenge + interpreter program,
 *   3. run the program, POST `api/jnn/v1/GenerateIT` → integrity token,
 *   4. mint a per-video token from that integrity token.
 *
 * The integrity token lasts hours; per-video tokens are cheap, so the instance
 * is cached by [OrinExtractor] and only re-created when it expires or throws.
 * Everything here is best-effort: a null token is a normal outcome and the
 * caller falls back to the plain ladder.
 */
class OrinPoToken(private val context: Context) {

    private val main = Handler(Looper.getMainLooper())

    private var webView: WebView? = null
    private var viewReady = false
    private var tokenReady = false
    private var initialising = false
    private var failure: String? = null
    private var expiresAtMs = 0L

    private val initWaiters = mutableListOf<(String?) -> Unit>()
    private var pendingIdentifier: String? = null
    private var mintCallback: ((String?, String?) -> Unit)? = null

    /** True once this instance can no longer mint; the caller should make a new one. */
    val isDead: Boolean
        get() = failure != null

    /**
     * Mints a poToken bound to [identifier]. The callback gets the token, or
     * null plus a one-line reason. Always called on the main thread.
     *
     * Two different identifiers are used in practice, and they are not
     * interchangeable (see NewPipeExtractor's `PoTokenProvider`): the **player**
     * token is minted with the video id and goes in
     * `serviceIntegrityDimensions`; the **streaming** token is minted with the
     * visitor id and is appended to the stream URLs as `pot`. Without the
     * streaming token the CDN answers 403 even when the player request passed.
     */
    fun mint(identifier: String, callback: (String?, String?) -> Unit) {
        main.post {
            if (failure != null) {
                callback(null, failure)
                return@post
            }
            if (tokenReady && System.currentTimeMillis() < expiresAtMs) {
                runMint(identifier, callback)
                return@post
            }
            initWaiters.add { error ->
                if (error != null) callback(null, error) else runMint(identifier, callback)
            }
            if (!initialising) start()
        }
    }

    // ───────────────────────────────────────────────────────────── initialising

    @SuppressLint("SetJavaScriptEnabled", "AddJavascriptInterface")
    private fun start() {
        initialising = true
        failure = null
        viewReady = false
        tokenReady = false
        webView?.destroy()
        webView = null
        try {
            val view = WebView(context)
            view.settings.apply {
                javaScriptEnabled = true
                domStorageEnabled = false
                userAgentString = Constants.UA
                // The page needs no network of its own: the BotGuard program
                // arrives inline in the challenge, and the two service calls are
                // made from Kotlin. Blocking loads also keeps this WebView from
                // touching the user's browsing.
                blockNetworkLoads = true
            }
            view.addJavascriptInterface(Bridge(), Constants.JS_INTERFACE)
            webView = view
            val html = context.assets.open(Constants.ASSET)
                .bufferedReader()
                .use { it.readText() }
                .replaceFirst("</script>", "\n${Constants.JS_INTERFACE}.onPageReady()</script>")
            view.loadDataWithBaseURL("https://www.youtube.com", html, "text/html", "utf-8", null)
        } catch (e: Throwable) {
            fail("could not start BotGuard: ${e.message}")
        }
    }

    private fun fetchChallenge() {
        Thread {
            try {
                val body = JSONArray().put(Constants.REQUEST_KEY).toString()
                val raw = postJson(Constants.CREATE_URL, body)
                val challenge = parseChallengeData(raw)
                main.post { runBotGuardProgram(challenge) }
            } catch (e: Throwable) {
                fail("challenge request failed: ${e.message}")
            }
        }.start()
    }

    private fun runBotGuardProgram(challengeJson: String) {
        val script = """
            try {
              data = $challengeJson
              runBotGuard(data).then(function (result) {
                this.webPoSignalOutput = result.webPoSignalOutput
                ${Constants.JS_INTERFACE}.onRunBotguardResult(result.botguardResponse)
              }, function (error) {
                ${Constants.JS_INTERFACE}.onJsError(String(error) + '\n' + (error && error.stack || ''))
              })
            } catch (error) {
              ${Constants.JS_INTERFACE}.onJsError(String(error) + '\n' + (error && error.stack || ''))
            }
        """.trimIndent()
        webView?.evaluateJavascript(script, null)
        main.postDelayed({
            if (!tokenReady && failure == null) fail("BotGuard did not answer in 20s")
        }, 20_000)
    }

    private fun exchangeForIntegrityToken(botguardResponse: String) {
        Thread {
            try {
                val body = JSONArray().put(Constants.REQUEST_KEY).put(botguardResponse).toString()
                val raw = postJson(Constants.GENERATE_IT_URL, body)
                val parsed = parseIntegrityTokenData(raw)
                main.post {
                    webView?.evaluateJavascript("this.integrityToken = ${parsed.first}", null)
                    tokenReady = true
                    // 10 minutes of margin, as LibreTube does.
                    expiresAtMs = System.currentTimeMillis() + (parsed.second - 600) * 1000L
                    initialising = false
                    Log.d(Constants.TAG, "poToken generator ready (${parsed.second}s)")
                    flushInitWaiters(null)
                }
            } catch (e: Throwable) {
                fail("integrity token request failed: ${e.message}")
            }
        }.start()
    }

    // ────────────────────────────────────────────────────────────────── minting

    private fun runMint(identifier: String, callback: (String?, String?) -> Unit) {
        if (pendingIdentifier != null) {
            callback(null, "another token is being minted")
            return
        }
        pendingIdentifier = identifier
        mintCallback = callback
        val bytes = identifier.toByteArray()
        val u8 = "new Uint8Array([" + bytes.joinToString(",") { (it.toInt() and 0xFF).toString() } + "])"
        val script = """
            try {
              poTokenU8 = obtainPoToken(webPoSignalOutput, integrityToken, $u8)
              if (!(poTokenU8 instanceof Uint8Array)) throw new Error('ODM:Invalid')
              var out = ''
              for (var i = 0; i < poTokenU8.length; i++) {
                if (i !== 0) out += ','
                out += poTokenU8[i]
              }
              ${Constants.JS_INTERFACE}.onPoToken(out)
            } catch (error) {
              ${Constants.JS_INTERFACE}.onPoTokenError(String(error) + '\n' + (error && error.stack || ''))
            }
        """.trimIndent()
        webView?.evaluateJavascript(script, null)
        main.postDelayed({
            if (pendingIdentifier == identifier) {
                deliver(null, "minting the token timed out")
            }
        }, 10_000)
    }

    private fun deliver(token: String?, error: String?) {
        val callback = mintCallback ?: return
        mintCallback = null
        pendingIdentifier = null
        callback(token, error)
    }

    // ──────────────────────────────────────────────────────── JS → Kotlin bridge

    inner class Bridge {
        @JavascriptInterface
        fun onPageReady() {
            main.post {
                if (!viewReady) {
                    viewReady = true
                    fetchChallenge()
                }
            }
        }

        @JavascriptInterface
        fun onJsError(message: String) {
            fail("BotGuard JavaScript: $message")
        }

        @JavascriptInterface
        fun onRunBotguardResult(botguardResponse: String) {
            main.post { exchangeForIntegrityToken(botguardResponse) }
        }

        @JavascriptInterface
        fun onPoToken(csv: String) {
            val token = try {
                u8ToBase64(csv)
            } catch (e: Throwable) {
                null
            }
            main.post {
                if (token.isNullOrEmpty()) deliver(null, "token was not valid base64") else deliver(token, null)
            }
        }

        @JavascriptInterface
        fun onPoTokenError(message: String) {
            main.post { deliver(null, message) }
        }
    }

    private fun fail(message: String) {
        main.post {
            failure = message
            initialising = false
            Log.w(Constants.TAG, "poToken: $message")
            flushInitWaiters(message)
            if (mintCallback != null) deliver(null, message)
        }
    }

    private fun flushInitWaiters(error: String?) {
        val waiters = initWaiters.toList()
        initWaiters.clear()
        waiters.forEach { it(error) }
    }

    fun close() {
        main.post {
            try {
                webView?.destroy()
            } catch (_: Throwable) {
            }
            webView = null
            tokenReady = false
        }
    }

    // ─────────────────────────────────────────────────────────────────-- parsing

    /**
     * `/api/jnn/v1/Create` answers a nested array; the second element is
     * sometimes a scrambled copy of the same challenge (each base64 byte shifted
     * by 97) and the first is the challenge itself.
     */
    private fun parseChallengeData(raw: String): String {
        val outer = JSONArray(raw)
        val inner: JSONArray = if (outer.length() > 1 && outer.opt(1) is String) {
            JSONArray(descramble(outer.getString(1)))
        } else {
            outer.getJSONArray(0)
        }
        val interpreter = inner.optJSONArray(1)
        val resource = inner.optJSONArray(2)
        val out = JSONObject()
            .put("messageId", inner.getString(0))
            .put(
                "interpreterJavascript",
                JSONObject().put(
                    "privateDoNotAccessOrElseSafeScriptWrappedValue",
                    firstString(interpreter),
                ).put(
                    "privateDoNotAccessOrElseTrustedResourceUrlWrappedValue",
                    firstString(resource),
                ),
            )
            .put("interpreterHash", inner.getString(3))
            .put("program", inner.getString(4))
            .put("globalName", inner.getString(5))
            .put("clientExperimentsStateBlob", inner.getString(7))
        return out.toString()
    }

    private fun firstString(array: JSONArray?): Any {
        if (array == null) return JSONObject.NULL
        for (i in 0 until array.length()) {
            val value = array.opt(i)
            if (value is String) return value
        }
        return JSONObject.NULL
    }

    /** `[base64 integrity token, seconds until it expires]`. */
    private fun parseIntegrityTokenData(raw: String): Pair<String, Long> {
        val array = JSONArray(raw)
        val u8 = "new Uint8Array([" +
            base64Bytes(array.getString(0)).joinToString(",") { (it.toInt() and 0xFF).toString() } +
            "])"
        return u8 to array.getLong(1)
    }

    /** The scrambled challenge is base64 with every byte shifted by 97. */
    private fun descramble(scrambled: String): String =
        base64Bytes(scrambled).map { (it + 97).toByte() }.toByteArray().decodeToString()

    private fun base64Bytes(value: String): ByteArray {
        val normalised = value
            .replace('-', '+')
            .replace('_', '/')
            .replace('.', '=')
        return Base64.decode(normalised, Base64.DEFAULT)
    }

    /** Comma-separated bytes → the URL-safe base64 poTokens are carried in. */
    private fun u8ToBase64(csv: String): String {
        val bytes = csv.split(",")
            .filter { it.isNotBlank() }
            .map { it.trim().toInt().toByte() }
            .toByteArray()
        return Base64.encodeToString(bytes, Base64.NO_WRAP)
            .replace("+", "-")
            .replace("/", "_")
    }

    // ───────────────────────────────────────────────────────────────────-- http

    private fun postJson(url: String, body: String): String {
        val connection = URL(url).openConnection() as HttpURLConnection
        try {
            connection.requestMethod = "POST"
            connection.connectTimeout = 15_000
            connection.readTimeout = 20_000
            connection.doOutput = true
            connection.setRequestProperty("User-Agent", Constants.UA)
            connection.setRequestProperty("Accept", "application/json")
            connection.setRequestProperty("Content-Type", "application/json+protobuf")
            connection.setRequestProperty("x-goog-api-key", Constants.GOOGLE_API_KEY)
            connection.setRequestProperty("x-user-agent", "grpc-web-javascript/0.1")
            connection.outputStream.use { it.write(body.toByteArray()) }
            val code = connection.responseCode
            val stream = if (code in 200..299) connection.inputStream else connection.errorStream
            val text = stream?.bufferedReader()?.use { it.readText() } ?: ""
            if (code !in 200..299) throw IllegalStateException("HTTP $code")
            return text
        } finally {
            connection.disconnect()
        }
    }

    /** Not a second `companion object`; the extractor owns the channel names. */
    private object Constants {
        const val ASSET = "po_token.html"
        const val JS_INTERFACE = "OrinBotGuard"
        const val TAG = "OrinPoToken"
        const val UA =
            "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 " +
                "(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.3"
        const val GOOGLE_API_KEY = "AIzaSyDyT5W0Jh49F30Pqqtyfdf7pDLFKLJoAnw"
        const val REQUEST_KEY = "O43z0dpjhgX20SCx4KAo"
        const val CREATE_URL = "https://www.youtube.com/api/jnn/v1/Create"
        const val GENERATE_IT_URL = "https://www.youtube.com/api/jnn/v1/GenerateIT"
    }
}
