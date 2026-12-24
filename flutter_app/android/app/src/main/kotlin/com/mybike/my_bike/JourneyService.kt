package com.mybike.my_bike

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import androidx.core.app.NotificationCompat
import java.text.DateFormat
import java.util.Calendar
import java.util.Date
import java.util.Locale

/**
 * Follows one journey in a vehicle, from when the phone notices it until it is over, and then asks
 * with what it was. It always shows that it does, and a trip that was started by hand comes first.
 */
class JourneyService : Service(), LocationListener {

    companion object {
        private const val CHANNEL = "mybike_journey"
        private const val CHANNEL_ASK = "mybike_journey_ask"
        private const val NOTE = 2201
        const val NOTE_ASK = 2202
        private const val ACTION_STOP = "com.mybike.my_bike.action.JOURNEY_STOP"
        private const val ACTION_TODAY = "com.mybike.my_bike.action.JOURNEY_NOT_TODAY"
        private const val EVERY_MS = 4_000L
        private const val MOST_MS = 10 * 3600_000L

        /** The journey that is followed now, or 0. */
        @Volatile
        var running = 0L
        private var rest = JourneyMath.Rest()

        fun gotOut() {
            rest.out = true
        }

        fun begin(c: Context) {
            if (running != 0L || RideLocationService.isRunning || LentService.running || !JourneyReceiver.mayRun(c)) return
            val go = Intent(c, JourneyService::class.java)
            try {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) c.startForegroundService(go) else c.startService(go)
            } catch (_: Exception) {
                // This phone does not let an app begin by itself. The app says so in its settings.
                JourneyLog.prefs(c).edit().putLong("refused_at", System.currentTimeMillis()).apply()
            }
        }

        fun ending(c: Context): Intent = Intent(c, JourneyService::class.java).setAction(ACTION_STOP)

        fun midnight(): Long = Calendar.getInstance().apply {
            add(Calendar.DAY_OF_YEAR, 1)
            set(Calendar.HOUR_OF_DAY, 0); set(Calendar.MINUTE, 0); set(Calendar.SECOND, 0)
        }.timeInMillis
    }

    private val hand = Handler(Looper.getMainLooper())
    private var place: LocationManager? = null
    private val look = object : Runnable {
        override fun run() {
            val now = System.currentTimeMillis()
            when {
                running == 0L -> return
                // A trip was started by hand meanwhile: that one is the truth.
                RideLocationService.isRunning || LentService.running -> finish(keep = false)
                rest.over(now) || now - running > MOST_MS -> finish(keep = true)
                else -> hand.postDelayed(this, 20_000)
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        try {
            show()
        } catch (_: Exception) {
            stopSelf()
            return START_NOT_STICKY
        }
        when (intent?.action) {
            ACTION_STOP -> finish(keep = true)
            ACTION_TODAY -> {
                JourneyLog.prefs(this).edit().putLong("paused_until", midnight()).apply()
                finish(keep = false)
            }
            else -> if (running == 0L) start()
        }
        return START_NOT_STICKY
    }

    private fun start() {
        running = System.currentTimeMillis()
        rest = JourneyMath.Rest()
        // Without a single position it still has to end.
        val began = running
        hand.postDelayed({ if (running == began && !JourneyLog.open(this, began).exists()) finish(keep = false) }, 5 * 60_000)
        hand.postDelayed(look, 20_000)
        try {
            place = (getSystemService(Context.LOCATION_SERVICE) as LocationManager).also {
                it.requestLocationUpdates(LocationManager.GPS_PROVIDER, EVERY_MS, 0f, this, Looper.getMainLooper())
            }
        } catch (_: SecurityException) {
            finish(keep = false)
        } catch (_: Exception) {
            finish(keep = false)
        }
    }

    override fun onLocationChanged(l: Location) {
        if (running == 0L) return
        val p = JourneyMath.P(l.time, l.latitude, l.longitude, l.accuracy, if (l.hasSpeed()) l.speed else -1f)
        rest.add(p.copy(t = System.currentTimeMillis()))
        JourneyLog.add(this, running, p)
    }

    @Deprecated("Deprecated in Java")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}
    override fun onProviderEnabled(provider: String) {}
    override fun onProviderDisabled(provider: String) {}

    private fun finish(keep: Boolean) {
        val id = running
        running = 0
        hand.removeCallbacksAndMessages(null)
        try {
            place?.removeUpdates(this)
        } catch (_: Exception) {
        }
        if (id != 0L) {
            if (keep) JourneyLog.close(this, id)?.let { ask(it) } else JourneyLog.open(this, id).delete()
        }
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun channel(id: String, name: String, level: Int) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).createNotificationChannel(NotificationChannel(id, name, level).apply { setShowBadge(id == CHANNEL_ASK) })
        }
    }

    private fun toApp() = PendingIntent.getActivity(
        this, 32, Intent(this, MainActivity::class.java).setAction(MainActivity.ACTION_JOURNEY).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP),
        PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun tap(action: String, n: Int) = PendingIntent.getService(
        this, n, Intent(this, JourneyService::class.java).setAction(action), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
    )

    private fun show() {
        channel(CHANNEL, JourneyLog.word(this, "Travel history"), NotificationManager.IMPORTANCE_LOW)
        val note = NotificationCompat.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_stat_bike)
            .setContentTitle(JourneyLog.word(this, "Following this journey"))
            .setContentText(JourneyLog.word(this, "My Bike asks afterwards how you went."))
            .setOngoing(true).setOnlyAlertOnce(true).setPriority(NotificationCompat.PRIORITY_LOW).setContentIntent(toApp())
            .addAction(0, JourneyLog.word(this, "I am there"), tap(ACTION_STOP, 33))
            .addAction(0, JourneyLog.word(this, "Not today"), tap(ACTION_TODAY, 34)).build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) startForeground(NOTE, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION) else startForeground(NOTE, note)
    }

    private fun ask(way: List<JourneyMath.P>) {
        channel(CHANNEL_ASK, JourneyLog.word(this, "How did you go?"), NotificationManager.IMPORTANCE_DEFAULT)
        val clock = DateFormat.getTimeInstance(DateFormat.SHORT, Locale.ENGLISH)
        // Several can wait, for example after a stop at the pump.
        val waiting = JourneyLog.finished(this).size
        val last = String.format(Locale.US, "%.1f km, %s – %s", JourneyMath.distance(way) / 1000, clock.format(Date(way.first().t)), clock.format(Date(way.last().t)))
        try {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(
                NOTE_ASK,
                NotificationCompat.Builder(this, CHANNEL_ASK).setSmallIcon(R.drawable.ic_stat_bike).setContentTitle(JourneyLog.word(this, "How did you go?"))
                    .setContentText(if (waiting > 1) "$waiting ${JourneyLog.word(this, "trips. Say for each one what it was.")}" else last).setAutoCancel(true).setContentIntent(toApp()).build(),
            )
        } catch (_: SecurityException) {
            // Notifications are off; the app asks when it is opened.
        }
    }

    override fun onDestroy() {
        hand.removeCallbacksAndMessages(null)
        try {
            place?.removeUpdates(this)
        } catch (_: Exception) {
        }
        running = 0
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
