package org.sigoura.sigoura_app

import android.content.Context
import android.content.SharedPreferences
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val PREFERENCES_CHANNEL = "org.sigoura.app/preferences"
        private const val PREFS_FILE_NAME = "sigoura_preferences"

        private const val KEY_DISCLAIMER_ACCEPTED = "disclaimer_accepted"
        private const val KEY_DISCLAIMER_VERSION = "disclaimer_accepted_version"
        private const val KEY_SELECTED_LOCALE = "selected_locale"

        private val ALLOWED_KEYS = setOf(
            KEY_DISCLAIMER_ACCEPTED,
            KEY_DISCLAIMER_VERSION,
            KEY_SELECTED_LOCALE,
        )
        private val SUPPORTED_LOCALES = setOf("el", "en")
    }

    override fun shouldRestoreAndSaveState(): Boolean = false

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            PREFERENCES_CHANNEL,
        ).setMethodCallHandler(::handlePreferencesCall)
    }

    private fun preferences(): SharedPreferences =
        applicationContext.getSharedPreferences(PREFS_FILE_NAME, Context.MODE_PRIVATE)

    private fun scrubDisallowedKeys(prefs: SharedPreferences) {
        val unexpected = prefs.all.keys.filterNot { ALLOWED_KEYS.contains(it) }
        if (unexpected.isEmpty()) {
            return
        }
        val editor = prefs.edit()
        for (key in unexpected) {
            editor.remove(key)
        }
        editor.apply()
    }

    private fun handlePreferencesCall(call: MethodCall, result: MethodChannel.Result) {
        val prefs = preferences()
        scrubDisallowedKeys(prefs)

        when (call.method) {
            "readPreferences" -> {
                val accepted = try {
                    prefs.getBoolean(KEY_DISCLAIMER_ACCEPTED, false)
                } catch (_: ClassCastException) {
                    false
                }
                val rawVersion = try {
                    prefs.getString(KEY_DISCLAIMER_VERSION, null)?.trim()
                } catch (_: ClassCastException) {
                    null
                }
                val validVersion = if (!rawVersion.isNullOrEmpty()) rawVersion else null
                val rawLocale = try {
                    prefs.getString(KEY_SELECTED_LOCALE, null)
                } catch (_: ClassCastException) {
                    null
                }
                val locale = if (rawLocale != null && SUPPORTED_LOCALES.contains(rawLocale)) {
                    rawLocale
                } else {
                    "el"
                }

                result.success(
                    mapOf(
                        KEY_DISCLAIMER_ACCEPTED to (accepted && validVersion != null),
                        KEY_DISCLAIMER_VERSION to if (accepted) validVersion else null,
                        KEY_SELECTED_LOCALE to locale,
                    ),
                )
            }

            "writeDisclaimerAcceptance" -> {
                val version = call.argument<String>("version")?.trim()
                if (version.isNullOrEmpty()) {
                    result.error(
                        "INVALID_VERSION",
                        "Non-empty disclaimer version is required.",
                        null,
                    )
                    return
                }
                prefs.edit()
                    .putBoolean(KEY_DISCLAIMER_ACCEPTED, true)
                    .putString(KEY_DISCLAIMER_VERSION, version)
                    .apply()
                result.success(null)
            }

            "clearDisclaimerAcceptance" -> {
                prefs.edit()
                    .putBoolean(KEY_DISCLAIMER_ACCEPTED, false)
                    .remove(KEY_DISCLAIMER_VERSION)
                    .apply()
                result.success(null)
            }

            "writeSelectedLocale" -> {
                val locale = call.argument<String>("locale")
                if (locale == null || !SUPPORTED_LOCALES.contains(locale)) {
                    result.error(
                        "INVALID_LOCALE",
                        "Only 'el' and 'en' locale codes are permitted.",
                        null,
                    )
                    return
                }
                prefs.edit()
                    .putString(KEY_SELECTED_LOCALE, locale)
                    .apply()
                result.success(null)
            }

            else -> result.notImplemented()
        }
    }
}
