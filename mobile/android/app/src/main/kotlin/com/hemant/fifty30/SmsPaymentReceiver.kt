package com.hemant.fifty30

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.provider.Telephony

/**
 * "Read bank SMS directly" (off until turned on in Catch payments, and only with the SMS
 * permission). Android hands every new SMS here even when the SMS app's notifications are muted or
 * grouped. Only messages from bank-style senders (letters, like "VM-HDFCBK") are looked at, never
 * a person's number, and only payments going out; the rest is dropped on the spot. Nothing is
 * stored except the caught payment, and nothing leaves the phone until the user taps Add.
 */
class SmsPaymentReceiver : BroadcastReceiver() {

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Telephony.Sms.Intents.SMS_RECEIVED_ACTION || !enabled(context)) return
        val parts = try {
            Telephony.Sms.Intents.getMessagesFromIntent(intent)
        } catch (e: Exception) {
            null
        } ?: return
        // A long SMS arrives in parts: put each sender's parts back together.
        parts.filterNotNull()
            .groupBy { it.displayOriginatingAddress.orEmpty() }
            .forEach { (sender, messages) ->
                if (!bankSender(sender)) return@forEach
                val body = messages.joinToString("") { it.displayMessageBody.orEmpty() }.trim()
                val at = messages.minOf { it.timestampMillis }.takeIf { it > 0 } ?: System.currentTimeMillis()
                val payment = PaymentText.read(body) ?: return@forEach
                if (!Seen.firstTime(context, payment.amountPaise, body, at)) return@forEach
                val id = CaughtPayments.add(context, payment, body, at)
                PaymentAsk.post(context, payment, body, id)
            }
    }

    companion object {
        private const val PREFS = "fifty30.sms"
        private const val KEY = "enabled"

        fun enabled(context: Context): Boolean =
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getBoolean(KEY, false)

        fun setEnabled(context: Context, on: Boolean) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putBoolean(KEY, on).apply()
        }

        // Banks send from short codes with letters ("AX-ICICIB", "JD-HDFCBK-S"); people from numbers.
        fun bankSender(sender: String): Boolean = sender.any { it.isLetter() }
    }
}
