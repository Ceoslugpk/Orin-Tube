package dev.orin.orintube

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.MethodChannel

/**
 * Which launcher entry point is enabled.
 *
 * Android has no "setIcon" call. An app that offers icon variants ships one
 * `<activity-alias>` per variant — all pointing at [MainActivity], each with its
 * own icon — and enables exactly one. The launchable entry in the launcher is the
 * alias, so switching means flipping component states, which is a
 * PackageManager call and therefore has to live here.
 *
 * The aliases are declared statically in AndroidManifest.xml; [ALIASES] has to be
 * kept in step with it, which is why the Dart side asks for the list instead of
 * assuming one.
 */
class OrinIconAlias(private val context: Context) : MethodChannel.MethodCallHandler {

    override fun onMethodCall(call: io.flutter.plugin.common.MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "available" -> result.success(available())
            "current" -> result.success(current())
            "set" -> {
                val id = call.argument<String>("id")
                if (id == null || !ALIASES.containsKey(id)) {
                    result.error("unknown-icon", "no launcher alias called $id", null)
                    return
                }
                result.success(set(id))
            }
            else -> result.notImplemented()
        }
    }

    /** Variants this build actually declares. */
    private fun available(): List<Map<String, String>> = ALIASES.entries.map { (id, label) ->
        mapOf("id" to id, "label" to label)
    }

    /** The enabled alias, or null when the manifest is in an unexpected state. */
    private fun current(): String? {
        val pm = context.packageManager
        for (id in ALIASES.keys) {
            val component = ComponentName(context.packageName, "$PREFIX${id.capitalized()}")
            val state = pm.getComponentEnabledSetting(component)
            val enabled = state == PackageManager.COMPONENT_ENABLED_STATE_ENABLED ||
                (state == PackageManager.COMPONENT_ENABLED_STATE_DEFAULT)
            if (enabled) return id
        }
        return null
    }

    /**
     * Enables [id] and disables the rest.
     *
     * The new alias is enabled *first*: disabling the component that the user
     * just tapped can remove the launcher entry mid-transition, and Android does
     * not promise the activity survives that. `DONT_KILL_APP` keeps the running
     * process alive, so the settings screen does not disappear under the finger.
     */
    private fun set(id: String): Boolean {
        val pm = context.packageManager
        return try {
            for (variant in ALIASES.keys) {
                val component = ComponentName(context.packageName, "$PREFIX${variant.capitalized()}")
                val wanted = variant == id
                pm.setComponentEnabledSetting(
                    component,
                    if (wanted) PackageManager.COMPONENT_ENABLED_STATE_ENABLED
                    else PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                    PackageManager.DONT_KILL_APP,
                )
            }
            true
        } catch (e: SecurityException) {
            false
        } catch (e: IllegalArgumentException) {
            false
        }
    }

    private fun String.capitalized(): String =
        replaceFirstChar { if (it.isLowerCase()) it.titlecase() else it.toString() }

    companion object {
        const val CHANNEL = "tube.orin/icon"

        /** Alias class suffix (after [PREFIX]) -> label shown in Settings. */
        private val ALIASES = linkedMapOf(
            "default" to "Orin",
            "mono" to "Mono",
            "light" to "Light",
        )

        private const val PREFIX = "Icon"
    }
}
