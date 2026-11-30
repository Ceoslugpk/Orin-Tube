package dev.orin.orintube

import android.app.PictureInPictureParams
import android.content.pm.PackageManager
import android.net.ConnectivityManager
import android.net.NetworkCapabilities
import android.os.Build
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
 *
 * PiP has to survive configuration changes (the activity is recreated when the
 * user resizes the PiP window), which is why `configChanges` in the manifest
 * includes `screenSize|smallestScreenSize|screenLayout`.
 */
private const val NETWORK_CHANNEL = "dev.orin.orintube/network"

class MainActivity : FlutterActivity() {

    private var extractor: OrinExtractor? = null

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
    }
}
