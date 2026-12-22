package com.hemant.fifty30

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/**
 * "Catch payments automatically". With notification access turned on (Android Settings), Android
 * shows this service every notification. It looks only at SMS and UPI apps, and only at payments
 * going out; everything else is dropped on the spot. Nothing is stored or sent anywhere: for a
 * payment it posts "Paid ₹450 to Zomato? Add it to Fifty30", and only a tap on that hands the
 * message to Smart add, where the user checks it before saving.
 */
class PaymentNotificationListener : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        if (sbn.packageName == packageName || sbn.packageName !in WATCHED) return
        val notification = sbn.notification ?: return
        if (notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val extras = notification.extras ?: return
        val text = listOfNotNull(
            extras.getCharSequence(Notification.EXTRA_TITLE),
            extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: extras.getCharSequence(Notification.EXTRA_TEXT),
        ).joinToString(" ").trim()
        val payment = PaymentText.read(text) ?: return
        if (!Seen.firstTime(this, payment.amountPaise, sbn.postTime)) return
        ask(payment, text)
    }

    private fun ask(payment: PaymentText.Payment, message: String) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL, "Payments to add", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "Payments spotted in bank messages and UPI apps, to add in one tap"
                }
            )
        }
        val id = (payment.amountPaise xor System.currentTimeMillis()).toInt()
        val open = Intent(this, MainActivity::class.java).apply {
            action = MainActivity.ADD_PAYMENT
            putExtra(Intent.EXTRA_TEXT, message.take(1000))
            putExtra(MainActivity.EXTRA_NOTIFICATION_ID, id)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val tap = PendingIntent.getActivity(
            this, id, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val title = "Paid ${PaymentText.rupees(payment.amountPaise)}" +
            (payment.payee?.let { " to $it" } ?: "") + "?"
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(this, CHANNEL)
        else Notification.Builder(this)
        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_fifty30)
            .setContentTitle(title)
            .setContentText("Tap to add it to Fifty30. Swipe away if it isn't yours to track.")
            .setContentIntent(tap)
            .setAutoCancel(true)
            .addAction(Notification.Action.Builder(null, "Add it", tap).build())
            .build()
        manager.notify(TAG, id, notification)
    }

    companion object {
        const val CHANNEL = "payments"
        const val TAG = "fifty30-payment"

        /** SMS apps (bank messages) and UPI apps. Shown in the app, so people see what is read. */
        val WATCHED = setOf(
            // SMS
            "com.google.android.apps.messaging",
            "com.samsung.android.messaging",
            "com.android.mms",
            "com.android.messaging",
            "com.miui.smsextra",
            "com.oneplus.mms",
            "com.truecaller",
            // UPI
            "com.google.android.apps.nbu.paisa.user",
            "com.phonepe.app",
            "net.one97.paytm",
            "in.org.npci.upiapp",
            "in.amazon.mShop.android.shopping",
            "com.dreamplug.androidapp",
            "com.mobikwik_new",
            "money.super.payments",
        )
    }
}

/** Reads a payment out of a notification, on the phone: an amount going out, and who to. */
object PaymentText {
    data class Payment(val amountPaise: Long, val payee: String?)

    private val amount = Regex("(?:₹|\\brs\\.?|\\binr)\\s*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)", RegexOption.IGNORE_CASE)
    private val debit = Regex(
        "\\b(debited|spent|paid|sent|withdrawn|purchase|payment of|transferred|txn of)\\b", RegexOption.IGNORE_CASE
    )
    private val credit = Regex("\\b(credited|received|refund(?:ed)?|cashback)\\b", RegexOption.IGNORE_CASE)
    private val otp = Regex("\\b(otp|one[ -]time password|verification code)\\b", RegexOption.IGNORE_CASE)
    // Reminders and offers mention amounts too ("Pay Rs 499 to renew"): those aren't payments made.
    private val notMade = Regex(
        "\\b(due|request(?:ed|s)?|collect|offer|cashback upto|win|reminder|failed|declined|reversed)\\b",
        RegexOption.IGNORE_CASE
    )
    private val madeForSure = Regex("\\b(debited|spent|withdrawn)\\b", RegexOption.IGNORE_CASE)
    private val vpa = Regex("\\bto\\s+(?:vpa\\s+)?([a-z][a-z._-]{1,30})[0-9]*@", RegexOption.IGNORE_CASE)
    private val payee = Regex(
        "\\b(?:paid to|sent to|to|at)\\s+([A-Za-z][A-Za-z&'. ]{1,28}?)(?=\\s+(?:on|ref|upi|via|using|from|avl)\\b|[.,;:]|\\s*$)",
        RegexOption.IGNORE_CASE
    )

    fun read(text: String): Payment? {
        if (text.isBlank() || otp.containsMatchIn(text) || !debit.containsMatchIn(text)) return null
        // A clear "debited/spent" settles it; otherwise reminders, requests and failures are skipped.
        if (!madeForSure.containsMatchIn(text) && notMade.containsMatchIn(text)) return null
        if (credit.containsMatchIn(text) && !Regex("\\bdebited\\b", RegexOption.IGNORE_CASE).containsMatchIn(text)) return null
        val match = amount.find(text) ?: return null
        val paise = match.groupValues[1].replace(",", "").toBigDecimalOrNull()?.movePointRight(2)?.toLong() ?: return null
        if (paise <= 0 || paise > 1_000_000_000L) return null
        val name = vpa.find(text)?.groupValues?.get(1)?.replace(Regex("[._-]+"), " ")
            ?: payee.find(text)?.groupValues?.get(1)
        return Payment(paise, name?.trim()?.takeIf { it.length >= 2 }?.let(::titleCase))
    }

    fun rupees(paise: Long): String {
        val r = paise / 100
        val p = paise % 100
        return if (p == 0L) "₹$r" else "₹$r.${p.toString().padStart(2, '0')}"
    }

    private fun titleCase(s: String) =
        s.lowercase().split(" ").filter { it.isNotEmpty() }.joinToString(" ") { it.replaceFirstChar(Char::uppercase) }
}

/** The same payment often shows up twice (the UPI app and the bank's SMS): ask once. */
object Seen {
    private const val PREFS = "fifty30.payments.seen"
    private const val WINDOW_MS = 10 * 60 * 1000L

    @Synchronized
    fun firstTime(context: Context, amountPaise: Long, at: Long): Boolean {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val key = amountPaise.toString()
        val last = prefs.getLong(key, 0L)
        val editor = prefs.edit()
        // Old entries go, so the file stays tiny.
        prefs.all.forEach { (k, v) -> if (v is Long && at - v > WINDOW_MS) editor.remove(k) }
        if (last != 0L && at - last in 0..WINDOW_MS) {
            editor.apply()
            return false
        }
        editor.putLong(key, at).apply()
        return true
    }
}
