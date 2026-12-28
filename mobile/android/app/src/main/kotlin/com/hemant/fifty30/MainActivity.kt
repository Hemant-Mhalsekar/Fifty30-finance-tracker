package com.hemant.fifty30

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.pm.PackageManager
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import java.io.File
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

/**
 * Hands Flutter what started the app from outside (lib/core/incoming.dart):
 * - a message shared to Fifty30 (Share → Fifty30 in Messages), as text for Smart add;
 * - a screenshot or photo shared to Fifty30 (a GPay receipt, a bill), shrunk to a JPEG file;
 * - the "Add by voice" shortcut on the app icon (res/xml/shortcuts.xml), and the home screen
 *   widget's Speak and Add buttons (SpendWidget.kt).
 *
 * A FlutterFragmentActivity, because App lock's fingerprint prompt (local_auth) needs one.
 */
class MainActivity : FlutterFragmentActivity() {

    private var channel: MethodChannel? = null
    private var initial: Map<String, String>? = null

    // CSV import: the answer waiting for the system file picker to come back.
    private var pendingCsv: MethodChannel.Result? = null

    // "Read bank SMS directly": the answer waiting for Android's permission prompt.
    private var pendingSms: MethodChannel.Result? = null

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
                    // The home screen widget's numbers (SpendWidget); no amount means signed out.
                    "updateWidget" -> {
                        SpendWidget.save(
                            this,
                            call.argument<String>("amount"),
                            call.argument<String>("detail"),
                            call.argument<Boolean>("over") ?: false,
                        )
                        result.success(null)
                    }
                    // CSV import: Android's own file picker; the file's text comes back (null if none picked).
                    "pickCsv" -> pickCsv(result)
                    // Payments caught from notifications and not added or ignored yet (newest first).
                    "caughtPayments" -> result.success(CaughtPayments.all(this))
                    "dismissCaught" -> {
                        call.argument<Int>("id")?.let { id ->
                            CaughtPayments.remove(this, id)
                            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager)
                                .cancel(PaymentNotificationListener.TAG, id)
                        }
                        result.success(null)
                    }
                    // "Read bank SMS directly": whether it's on, and whether Android allows it.
                    "smsState" -> result.success(mapOf("on" to SmsPaymentReceiver.enabled(this), "allowed" to smsAllowed()))
                    "setSms" -> setSms(call.argument<Boolean>("on") ?: false, result)
                    // "Keep running": whether battery saving can stop Fifty30, and the prompt to stop that.
                    "keepsRunning" -> result.success(keepsRunning())
                    "keepRunning" -> {
                        keepRunning()
                        result.success(null)
                    }
                    // Settings → About: the website's privacy, terms and contact pages, in the browser.
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url != null && url.startsWith("https://")) {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
                            } catch (e: Exception) {
                                // No browser: nothing to open.
                            }
                        }
                        result.success(null)
                    }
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

    private fun pickCsv(result: MethodChannel.Result) {
        pendingCsv?.success(null)
        pendingCsv = result
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(
                Intent.EXTRA_MIME_TYPES,
                arrayOf("text/csv", "text/comma-separated-values", "text/plain", "application/csv",
                    "application/vnd.ms-excel", "application/octet-stream"),
            )
        }
        try {
            @Suppress("DEPRECATION")
            startActivityForResult(intent, PICK_CSV)
        } catch (e: Exception) {
            pendingCsv = null
            result.error("unavailable", "No file picker on this phone", null)
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != PICK_CSV) return
        val result = pendingCsv ?: return
        pendingCsv = null
        val uri = data?.data
        if (resultCode != RESULT_OK || uri == null) {
            result.success(null)
            return
        }
        try {
            // A statement is small; anything bigger is refused rather than read into memory.
            val bytes = contentResolver.openInputStream(uri)?.use { input ->
                val buffer = input.readBytes()
                if (buffer.size > MAX_CSV_BYTES) null else buffer
            }
            if (bytes == null) {
                result.error("too_big", "That file is too big for a statement", null)
            } else {
                result.success(String(bytes, Charsets.UTF_8))
            }
        } catch (e: Exception) {
            result.error("unreadable", "Couldn't read that file", null)
        }
    }

    private fun smsAllowed(): Boolean = Build.VERSION.SDK_INT < Build.VERSION_CODES.M ||
        checkSelfPermission(Manifest.permission.RECEIVE_SMS) == PackageManager.PERMISSION_GRANTED

    // Turning it on asks for the SMS permission first; it stays off if that's refused.
    private fun setSms(on: Boolean, result: MethodChannel.Result) {
        if (!on || smsAllowed()) {
            SmsPaymentReceiver.setEnabled(this, on && smsAllowed())
            result.success(SmsPaymentReceiver.enabled(this))
            return
        }
        pendingSms?.success(false)
        pendingSms = result
        requestPermissions(arrayOf(Manifest.permission.RECEIVE_SMS), REQUEST_SMS)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != REQUEST_SMS) return
        val result = pendingSms ?: return
        pendingSms = null
        val granted = grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
        SmsPaymentReceiver.setEnabled(this, granted)
        result.success(granted)
    }

    private fun keepsRunning(): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return (getSystemService(Context.POWER_SERVICE) as PowerManager).isIgnoringBatteryOptimizations(packageName)
    }

    // Android's own "Let Fifty30 always run in the background?" prompt; the battery list if a phone has none.
    private fun keepRunning() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return
        try {
            @Suppress("BatteryLife")
            startActivity(Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:$packageName")))
        } catch (e: Exception) {
            try {
                startActivity(Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            } catch (ignored: Exception) {
                // Nothing to open on this phone.
            }
        }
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
            // Opened: it no longer waits on Home.
            CaughtPayments.remove(this, id)
            val text = intent.getStringExtra(Intent.EXTRA_TEXT) ?: return null
            return mapOf("kind" to "share", "text" to text)
        }
        if (intent.action == Intent.ACTION_SEND && intent.type?.startsWith("text/") == true) {
            val text = intent.getStringExtra(Intent.EXTRA_TEXT)?.take(1000) ?: return null
            return mapOf("kind" to "share", "text" to text)
        }
        if (intent.action == Intent.ACTION_SEND && intent.type?.startsWith("image/") == true) {
            @Suppress("DEPRECATION")
            val uri = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM) ?: return null
            val path = shrink(uri) ?: return null
            return mapOf("kind" to "image", "path" to path)
        }
        if (intent.action == Intent.ACTION_VIEW && intent.data?.toString() == VOICE_LINK) {
            return mapOf("kind" to "voice")
        }
        // The widget's Add button.
        if (intent.action == Intent.ACTION_VIEW && intent.data?.toString() == SpendWidget.ADD_LINK) {
            return mapOf("kind" to "add")
        }
        return null
    }

    // The shared picture as a JPEG of at most MAX_SIDE px in the app's cache (replaced by the next
    // one), or null if it can't be read. Only the file's path crosses to Flutter.
    private fun shrink(uri: Uri): String? = try {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, bounds) }
        var sample = 1
        while (maxOf(bounds.outWidth, bounds.outHeight) / (sample * 2) >= MAX_SIDE) sample *= 2
        val decoded = contentResolver.openInputStream(uri)?.use {
            BitmapFactory.decodeStream(it, null, BitmapFactory.Options().apply { inSampleSize = sample })
        }
        decoded?.let { bitmap ->
            val scale = minOf(1f, MAX_SIDE.toFloat() / maxOf(bitmap.width, bitmap.height))
            val sized = if (scale < 1f) {
                Bitmap.createScaledBitmap(bitmap, (bitmap.width * scale).toInt().coerceAtLeast(1),
                    (bitmap.height * scale).toInt().coerceAtLeast(1), true)
            } else {
                bitmap
            }
            val file = File(cacheDir, "shared-picture.jpg")
            file.outputStream().use { sized.compress(Bitmap.CompressFormat.JPEG, 82, it) }
            file.absolutePath
        }
    } catch (e: Exception) {
        null
    }

    companion object {
        private const val MAX_SIDE = 1600
        private const val PICK_CSV = 4101
        private const val REQUEST_SMS = 4102
        private const val MAX_CSV_BYTES = 2 * 1024 * 1024
        private const val CHANNEL = "fifty30/incoming"
        const val VOICE_LINK = "fifty30://smart-add/voice"
        const val ADD_PAYMENT = "com.hemant.fifty30.ADD_PAYMENT"
        const val EXTRA_NOTIFICATION_ID = "fifty30.notification_id"
    }
}
