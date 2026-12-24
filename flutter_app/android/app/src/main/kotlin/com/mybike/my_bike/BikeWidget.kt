package com.mybike.my_bike

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.View
import android.widget.RemoteViews

/**
 * My Bike on the phone's home screen: how far the petrol lasts, and a trip with one tap. It shows
 * what the app told it last and asks nobody for anything, so it costs no battery and no data.
 */
class BikeWidget : AppWidgetProvider() {

    companion object {
        private val TEXTS = listOf("name", "range", "unit", "petrol", "today", "start")

        private fun kept(c: Context) = c.getSharedPreferences("widget", Context.MODE_PRIVATE)

        /** Null forgets everything, for signing out. */
        fun tell(c: Context, what: Map<*, *>?) {
            val edit = kept(c).edit().clear()
            if (what != null) {
                for (k in TEXTS) edit.putString(k, what[k] as? String)
                edit.putInt("left", (what["left"] as? Number ?: -1).toInt())
            }
            edit.commit()
            val m = AppWidgetManager.getInstance(c)
            for (id in m.getAppWidgetIds(ComponentName(c, BikeWidget::class.java))) draw(c, m, id)
        }

        /** Asks Android to put it on the home screen. False when the launcher cannot. */
        fun offer(c: Context): Boolean {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return false
            val m = AppWidgetManager.getInstance(c)
            return m.isRequestPinAppWidgetSupported && m.requestPinAppWidget(ComponentName(c, BikeWidget::class.java), null, null)
        }

        fun there(c: Context) = AppWidgetManager.getInstance(c).getAppWidgetIds(ComponentName(c, BikeWidget::class.java)).isNotEmpty()

        private fun open(c: Context, action: String?, n: Int) = PendingIntent.getActivity(
            c, n, Intent(c, MainActivity::class.java).setAction(action ?: Intent.ACTION_MAIN).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        private fun draw(c: Context, m: AppWidgetManager, id: Int) =
            m.updateAppWidget(id, view(c, m.getAppWidgetOptions(id).getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 110) >= 100))

        /** Without the room for all of it, the most important stays. */
        fun view(c: Context, tall: Boolean): RemoteViews {
            val k = kept(c)
            val v = RemoteViews(c.packageName, R.layout.bike_widget)
            fun text(view: Int, key: String, other: String? = null, show: Boolean = true) {
                val s = k.getString(key, null) ?: other
                v.setTextViewText(view, s ?: "")
                v.setViewVisibility(view, if (s.isNullOrEmpty() || !show) View.GONE else View.VISIBLE)
            }
            text(R.id.widget_name, "name", "My Bike", show = tall || k.getString("range", null) == null)
            text(R.id.widget_range, "range")
            text(R.id.widget_unit, "unit")
            text(R.id.widget_petrol, "petrol", show = tall)
            text(R.id.widget_today, "today", show = tall)
            text(R.id.widget_start, "start", "Start trip")
            val left = k.getInt("left", -1)
            v.setViewVisibility(R.id.widget_bar, if (left < 0) View.GONE else View.VISIBLE)
            v.setProgressBar(R.id.widget_bar, 100, left.coerceIn(0, 100), false)
            v.setOnClickPendingIntent(R.id.widget_all, open(c, null, 41))
            v.setOnClickPendingIntent(R.id.widget_start, open(c, MainActivity.ACTION_START, 42))
            return v
        }
    }

    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        for (id in ids) draw(context, manager, id)
    }

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle?) = draw(context, manager, id)
}
