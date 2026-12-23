package com.hemant.fifty30

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.widget.RemoteViews

/**
 * The home screen widget: what you can spend today, with Add (opens Add expense) and Speak (Smart
 * add, listening). Flutter sends the numbers whenever Home loads (lib/core/incoming.dart →
 * MainActivity "updateWidget"); they're kept here so the widget can draw itself after a restart.
 */
class SpendWidget : AppWidgetProvider() {

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        draw(context, manager, ids)
    }

    companion object {
        private const val PREFS = "fifty30_widget"
        const val ADD_LINK = "fifty30://add"

        /** New numbers from the app; null amount means signed out. */
        fun save(context: Context, amount: String?, detail: String?, over: Boolean) {
            context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
                .putString("amount", amount)
                .putString("detail", detail)
                .putBoolean("over", over)
                .apply()
            val manager = AppWidgetManager.getInstance(context)
            draw(context, manager, manager.getAppWidgetIds(ComponentName(context, SpendWidget::class.java)))
        }

        private fun draw(context: Context, manager: AppWidgetManager, ids: IntArray) {
            if (ids.isEmpty()) return
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val amount = prefs.getString("amount", null)
            val views = RemoteViews(context.packageName, R.layout.spend_widget)
            views.setTextViewText(R.id.widget_amount, amount ?: "–")
            views.setTextViewText(
                R.id.widget_detail,
                if (amount == null) context.getString(R.string.widget_signed_out) else prefs.getString("detail", "")
            )
            // resources.getColor(id) works on every Android version the app supports.
            @Suppress("DEPRECATION")
            val color = context.resources.getColor(
                if (prefs.getBoolean("over", false)) R.color.widget_danger else R.color.widget_text
            )
            views.setTextColor(R.id.widget_amount, color)
            views.setOnClickPendingIntent(R.id.widget_root, open(context, 0, null))
            views.setOnClickPendingIntent(R.id.widget_add, open(context, 1, ADD_LINK))
            views.setOnClickPendingIntent(R.id.widget_speak, open(context, 2, MainActivity.VOICE_LINK))
            manager.updateAppWidget(ids, views)
        }

        // Opens the app, or a link MainActivity knows ("fifty30://add", the voice link).
        private fun open(context: Context, code: Int, link: String?): PendingIntent {
            val intent = Intent(context, MainActivity::class.java).apply {
                if (link != null) {
                    action = Intent.ACTION_VIEW
                    data = Uri.parse(link)
                } else {
                    action = Intent.ACTION_MAIN
                    addCategory(Intent.CATEGORY_LAUNCHER)
                }
                flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP
            }
            return PendingIntent.getActivity(
                context, code, intent, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            )
        }
    }
}
