package com.hemant.fifty30

import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hands Flutter what started the app from outside (lib/core/incoming.dart):
 * - a message shared to Fifty30 (Share → Fifty30 in Messages), as text for Smart add;
 * - the "Add by voice" shortcut on the app icon (res/xml/shortcuts.xml).
 */
class MainActivity : FlutterActivity() {

    private var channel: MethodChannel? = null
    private var initial: Map<String, String>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        initial = read(intent)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL).also {
            it.setMethodCallHandler { call, result ->
                when (call.method) {
                    "initial" -> {
                        result.success(initial)
                        initial = null
                    }
                    // "Catch payments automatically": is notification access on, and where to turn it on.
                    "listenerEnabled" -> result.success(listenerEnabled())
                    "openListenerSettings" -> {
                        startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    // The app was already open (singleTop): pass the new one straight on.
    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        read(intent)?.let { channel?.invokeMethod("incoming", it) }
    }

    private fun listenerEnabled(): Boolean {
        val enabled = Settings.Secure.getString(contentResolver, "enabled_notification_listeners") ?: return false
        return enabled.split(":").any { it.substringBefore('/') == packageName }
    }

    private fun read(intent: Intent?): Map<String, String>? {
        if (intent == null) return null
        // "Paid ₹450 to Zomato? Add it": the payment's message goes to Smart add.
        if (intent.action == ADD_PAYMENT) {
            val id = intent.getIntExtra(EXTRA_NOTIFICATION_ID, 0)
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                .cancel(PaymentNotificationListener.TAG, id)
            val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return null
            return mapOf("kind" to "share", "text" to text)
        }
        if (intent.action == Intent.ACTION_SEND && intent.type?.startsWith("text/") == true) {
            val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.take(1000) ?: return null
            return mapOf("kind" to "share", "text" to text)
        }
        if (intent.action == Intent.ACTION_VIEW && intent.data?.toString() == VOICE_LINK) {
            return mapOf("kind" to "voice")
        }
        return null
    }

    companion object {
        private const val CHANNEL = "fifty30/incoming"
        const val VOICE_LINK = "fifty30://smart-add/voice"
        const val ADD_PAYMENT = "com.hemant.fifty30.ADD_PAYMENT"
        const val EXTRA_NOTIFICATION_ID = "fifty30.notification_id"
    }
}
