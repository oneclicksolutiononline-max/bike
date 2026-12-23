package com.mybike.my_bike

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.core.app.NotificationCompat

/**
 * Android closes an app to update it and does not open it again. The new version says that it
 * is ready, and one tap opens it. Only after an update that was started in My Bike itself.
 */
class UpdatedReceiver : BroadcastReceiver() {

    companion object {
        private const val ID = 1002
        private const val CHANNEL = "app_updated"

        private fun kept(context: Context) = context.getSharedPreferences("updated", Context.MODE_PRIVATE)

        fun expect(context: Context, title: String?, text: String?) {
            if (title != null) kept(context).edit().putString("title", title).putString("text", text).commit()
        }

        fun opened(context: Context) {
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(ID)
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != Intent.ACTION_MY_PACKAGE_REPLACED) return
        val title = kept(context).getString("title", null) ?: return
        val text = kept(context).getString("text", null)
        kept(context).edit().clear().apply()
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL, title, NotificationManager.IMPORTANCE_HIGH))
        }
        val open = PendingIntent.getActivity(
            context, ID, Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        manager.notify(ID, NotificationCompat.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_bike).setContentTitle(title).setContentText(text)
            .setPriority(NotificationCompat.PRIORITY_HIGH).setAutoCancel(true).setContentIntent(open).build())
    }
}
