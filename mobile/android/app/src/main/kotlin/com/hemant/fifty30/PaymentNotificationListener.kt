package com.hemant.fifty30

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification
import org.json.JSONArray
import org.json.JSONObject

/**
 * "Catch payments automatically". With notification access turned on (Android Settings), Android
 * shows this service every notification. It looks only at SMS, UPI and bank apps, and only at
 * payments going out; everything else is dropped on the spot. For a payment it posts "Paid ₹450 to
 * Zomato? Add it to Fifty30" and keeps it in a short list on the phone (CaughtPayments), so one
 * that was swiped away can still be added from Home. Nothing is sent anywhere until the user taps
 * Add and checks it in Smart add.
 */
class PaymentNotificationListener : NotificationListenerService() {

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        handle(sbn)
    }

    // Android (re)connected the service: look at what is on screen now, in case payments came in
    // while it was stopped. Messages already asked about are skipped by Seen.
    override fun onListenerConnected() {
        try {
            activeNotifications?.forEach { handle(it) }
        } catch (e: Exception) {
            // Not allowed yet, or the system is busy: the next notification still comes through.
        }
    }

    // Some phones stop the service to save battery: ask Android to start it again.
    override fun onListenerDisconnected() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            requestRebind(ComponentName(this, PaymentNotificationListener::class.java))
        }
    }

    private fun handle(sbn: StatusBarNotification) {
        if (sbn.packageName == packageName || sbn.packageName !in WATCHED) return
        val notification = sbn.notification ?: return
        // A group's summary repeats its children, which come on their own.
        if (notification.flags and Notification.FLAG_GROUP_SUMMARY != 0) return
        val now = System.currentTimeMillis()
        for ((text, at) in messages(notification, sbn.postTime)) {
            // A conversation keeps old messages: only recent ones can be new payments.
            if (now - at > MAX_AGE_MS) continue
            val payment = PaymentText.read(text) ?: continue
            if (!Seen.firstTime(this, payment.amountPaise, text, at)) continue
            val id = CaughtPayments.add(this, payment, text, at)
            PaymentAsk.post(this, payment, text, id)
        }
    }

    /**
     * Every message in a notification with its time: each line of a conversation (Google Messages
     * and most SMS apps group a sender's messages), each line of an inbox-style list, or the
     * notification's own text. The title (often the bank's sender id) goes in front of each.
     */
    private fun messages(notification: Notification, postTime: Long): List<Pair<String, Long>> {
        val extras = notification.extras ?: return emptyList()
        val title = extras.getCharSequence(Notification.EXTRA_TITLE)?.toString().orEmpty()
        val out = mutableListOf<Pair<String, Long>>()
        @Suppress("DEPRECATION")
        val conversation = extras.getParcelableArray(Notification.EXTRA_MESSAGES)
        conversation?.forEach { item ->
            val bundle = item as? Bundle ?: return@forEach
            val text = bundle.getCharSequence("text")?.toString() ?: return@forEach
            val time = bundle.getLong("time", postTime).takeIf { it > 0 } ?: postTime
            out += "$title $text".trim() to time
        }
        if (out.isEmpty()) {
            extras.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.forEach { line ->
                out += "$title $line".trim() to postTime
            }
        }
        if (out.isEmpty()) {
            val body = extras.getCharSequence(Notification.EXTRA_BIG_TEXT) ?: extras.getCharSequence(Notification.EXTRA_TEXT)
            if (body != null) out += "$title $body".trim() to postTime
        }
        return out
    }

    companion object {
        const val CHANNEL = "payments"
        const val TAG = "fifty30-payment"
        private const val MAX_AGE_MS = 30 * 60 * 1000L

        /** SMS apps (bank messages), UPI apps and bank apps. Listed in the app, so people see what is read. */
        val WATCHED = setOf(
            // SMS
            "com.google.android.apps.messaging",
            "com.samsung.android.messaging",
            "com.android.mms",
            "com.android.messaging",
            "com.miui.smsextra",
            "com.oneplus.mms",
            "com.coloros.mms",
            "com.vivo.message",
            "com.truecaller",
            // UPI and wallets
            "com.google.android.apps.nbu.paisa.user",
            "com.phonepe.app",
            "net.one97.paytm",
            "in.org.npci.upiapp",
            "in.amazon.mShop.android.shopping",
            "com.dreamplug.androidapp",
            "com.mobikwik_new",
            "money.super.payments",
            "com.naviapp",
            "indwin.c3.shareapp",
            "money.jupiter",
            "com.epifi.paisa",
            // Banks
            "com.snapwork.hdfc",
            "com.csam.icici.bank.imobile",
            "com.sbi.lotusintouch",
            "com.axis.mobile",
            "com.msf.kbank.mobile",
        )
    }
}

/** Reads a payment out of a notification, on the phone: an amount going out, and who to. */
object PaymentText {
    data class Payment(val amountPaise: Long, val payee: String?)

    private val amount = Regex("(?:₹|\\brs\\.?|\\binr)\\s*([0-9][0-9,]*(?:\\.[0-9]{1,2})?)", RegexOption.IGNORE_CASE)
    private val debit = Regex(
        "\\b(debited|debit|dr|spent|paid|sent|withdrawn|deducted|charged|purchase|payment of|payment successful|" +
            "transferred|txn of|transaction of|money sent|auto-?debit(?:ed)?|autopay)\\b",
        RegexOption.IGNORE_CASE
    )
    private val credit = Regex("\\b(credited|received|refund(?:ed)?|cashback|deposited)\\b", RegexOption.IGNORE_CASE)
    private val otp = Regex("\\b(otp|one[ -]time password|verification code)\\b", RegexOption.IGNORE_CASE)
    // Reminders, requests and offers mention amounts too ("Pay Rs 499 to renew"): not payments made.
    private val notMade = Regex(
        "\\b(due|request(?:ed|s)?|collect|offer|cashback upto|win|reminder|failed|declined|reversed|pending|" +
            "scheduled|will be|upcoming|bill generated|statement)\\b",
        RegexOption.IGNORE_CASE
    )
    private val madeForSure = Regex("\\b(debited|spent|withdrawn|deducted)\\b", RegexOption.IGNORE_CASE)
    // An amount right after these is a balance or a limit, not the payment.
    private val notTheAmount = Regex("(bal(ance)?|avl|available|limit|outstanding)[^0-9₹]{0,12}$", RegexOption.IGNORE_CASE)
    private val vpa = Regex("\\bto\\s+(?:vpa\\s+)?([a-z][a-z._-]{1,30})[0-9]*@", RegexOption.IGNORE_CASE)
    private val upiRef = Regex("\\bupi/(?:p2m|p2a|dr)/[0-9]+/([A-Za-z][A-Za-z &.'-]{1,28})", RegexOption.IGNORE_CASE)
    private val payee = Regex(
        "\\b(?:paid to|sent to|trf to|transfer to|to|at)\\s+([A-Za-z][A-Za-z&'. ]{1,28}?)" +
            "(?=\\s+(?:on|ref|upi|via|using|from|avl|for)\\b|[.,;:/]|\\s*$)",
        RegexOption.IGNORE_CASE
    )

    fun read(text: String): Payment? {
        if (text.isBlank() || otp.containsMatchIn(text) || !debit.containsMatchIn(text)) return null
        // A clear "debited/spent" settles it; otherwise reminders, requests and failures are skipped.
        if (!madeForSure.containsMatchIn(text) && notMade.containsMatchIn(text)) return null
        if (credit.containsMatchIn(text) && !madeForSure.containsMatchIn(text)) return null
        val match = amount.findAll(text).firstOrNull { m ->
            !notTheAmount.containsMatchIn(text.substring(maxOf(0, m.range.first - 24), m.range.first))
        } ?: return null
        val paise = match.groupValues[1].replace(",", "").toBigDecimalOrNull()?.movePointRight(2)?.toLong() ?: return null
        if (paise <= 0 || paise > 1_000_000_000L) return null
        val name = vpa.find(text)?.groupValues?.get(1)?.replace(Regex("[._-]+"), " ")
            ?: upiRef.find(text)?.groupValues?.get(1)
            ?: payee.find(text)?.groupValues?.get(1)
        return Payment(paise, name?.trim()?.takeIf { it.length >= 2 && !it.equals("your", true) }?.let(::titleCase))
    }

    fun rupees(paise: Long): String {
        val r = paise / 100
        val p = paise % 100
        return if (p == 0L) "₹$r" else "₹$r.${p.toString().padStart(2, '0')}"
    }

    private fun titleCase(s: String) =
        s.lowercase().split(" ").filter { it.isNotEmpty() }.joinToString(" ") { it.replaceFirstChar(Char::uppercase) }
}

/**
 * Asked about once: the exact same message is never asked about again (a day), and the same amount
 * within 3 minutes is taken as one payment seen twice (the UPI app and the bank's SMS).
 */
object Seen {
    private const val PREFS = "fifty30.payments.seen"
    private const val SAME_PAYMENT_MS = 3 * 60 * 1000L
    private const val KEEP_MS = 24 * 60 * 60 * 1000L

    @Synchronized
    fun firstTime(context: Context, amountPaise: Long, text: String, at: Long): Boolean {
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val now = System.currentTimeMillis()
        val message = "m:" + text.trim().lowercase().hashCode()
        val amount = "a:$amountPaise"
        val editor = prefs.edit()
        // Old entries go, so the file stays tiny.
        prefs.all.forEach { (k, v) -> if (v is Long && now - v > KEEP_MS) editor.remove(k) }
        val lastAmount = prefs.getLong(amount, 0L)
        val seen = prefs.contains(message) || (lastAmount != 0L && kotlin.math.abs(at - lastAmount) <= SAME_PAYMENT_MS)
        if (!seen) editor.putLong(message, now).putLong(amount, at)
        editor.apply()
        return !seen
    }
}

/**
 * The last payments caught, kept on the phone only (at most 30, for 7 days) so one that was missed
 * or swiped away can be added later from Home. Removed when added or ignored.
 */
object CaughtPayments {
    private const val PREFS = "fifty30.payments.caught"
    private const val KEY = "list"
    private const val MAX = 30
    private const val KEEP_MS = 7 * 24 * 60 * 60 * 1000L

    @Synchronized
    fun add(context: Context, payment: PaymentText.Payment, text: String, at: Long): Int {
        val id = ((payment.amountPaise * 31 + at) and 0x7fffffff).toInt()
        val list = load(context).filter { it.optInt("id") != id }.toMutableList()
        list.add(0, JSONObject().apply {
            put("id", id)
            put("amountPaise", payment.amountPaise)
            put("payee", payment.payee ?: JSONObject.NULL)
            put("text", text.take(1000))
            put("at", at)
        })
        save(context, list.take(MAX))
        return id
    }

    @Synchronized
    fun all(context: Context): List<Map<String, Any?>> = load(context).map { o ->
        mapOf(
            "id" to o.optInt("id"),
            "amountPaise" to o.optLong("amountPaise"),
            "payee" to (if (o.isNull("payee")) null else o.optString("payee")),
            "text" to o.optString("text"),
            "at" to o.optLong("at"),
        )
    }

    @Synchronized
    fun remove(context: Context, id: Int) {
        save(context, load(context).filter { it.optInt("id") != id })
    }

    private fun load(context: Context): List<JSONObject> {
        val raw = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getString(KEY, null) ?: return emptyList()
        val now = System.currentTimeMillis()
        return try {
            val array = JSONArray(raw)
            (0 until array.length()).map { array.getJSONObject(it) }.filter { now - it.optLong("at") <= KEEP_MS }
        } catch (e: Exception) {
            emptyList()
        }
    }

    private fun save(context: Context, list: List<JSONObject>) {
        val array = JSONArray()
        list.forEach { array.put(it) }
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putString(KEY, array.toString()).apply()
    }
}

/** "Paid ₹450 to Zomato? Add it to Fifty30": one notification, whichever way the payment was caught. */
object PaymentAsk {
    fun post(context: Context, payment: PaymentText.Payment, message: String, id: Int) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(PaymentNotificationListener.CHANNEL, "Payments to add", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    description = "Payments spotted in bank messages and UPI apps, to add in one tap"
                }
            )
        }
        val open = Intent(context, MainActivity::class.java).apply {
            action = MainActivity.ADD_PAYMENT
            putExtra(Intent.EXTRA_TEXT, message.take(1000))
            putExtra(MainActivity.EXTRA_NOTIFICATION_ID, id)
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        }
        val tap = PendingIntent.getActivity(
            context, id, open, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
        )
        val title = "Paid ${PaymentText.rupees(payment.amountPaise)}" +
            (payment.payee?.let { " to $it" } ?: "") + "?"
        @Suppress("DEPRECATION")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) Notification.Builder(context, PaymentNotificationListener.CHANNEL)
        else Notification.Builder(context)
        val notification = builder
            .setSmallIcon(R.drawable.ic_stat_fifty30)
            .setContentTitle(title)
            .setContentText("Tap to add it to Fifty30. Missed it? It waits on Home.")
            .setContentIntent(tap)
            .setAutoCancel(true)
            .addAction(Notification.Action.Builder(null, "Add it", tap).build())
            .build()
        manager.notify(PaymentNotificationListener.TAG, id, notification)
    }
}
