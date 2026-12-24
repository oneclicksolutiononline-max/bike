package com.mybike.my_bike

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.SharedPreferences
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import java.io.File
import java.net.HttpURLConnection
import java.net.URL
import java.util.Locale
import java.util.concurrent.Executors
import org.json.JSONObject

/**
 * Tells the owner of a lent vehicle where it is, from the start until the owner ends the trip.
 * It works by itself: with the phone locked, with My Bike closed, and it catches up after a time
 * without internet. It is started by a tap only, always shows its notification, and has no way
 * to end the trip.
 */
class LentService : Service(), LocationListener {

    companion object {
        private const val CHANNEL = "mybike_lent"
        private const val CHANNEL_LOUD = "mybike_lent_location"
        private const val NOTE = 2101
        private const val NOTE_OFF = 2102
        private const val NOTE_OVER = 2103
        const val ACTION_ENDED = "com.mybike.my_bike.action.LENT_ENDED"
        private const val EVERY_MS = 10_000L
        private const val PREFS = "lent"

        fun prefs(c: Context): SharedPreferences = c.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        private fun file(c: Context) = File(c.filesDir, "lent_fixes.csv")

        @Volatile
        var running = false
        private var waiting = 0
        private var online = true
        private var off = false
        private var lastFixAt = 0L
        private var speed = 0.0

        /** For the page in the app. Null when there is no lent trip on this phone. */
        fun state(c: Context): Map<String, Any?>? {
            val p = prefs(c)
            val token = p.getString("token", null) ?: return null
            return mapOf(
                "token" to token, "key" to p.getString("key", null), "owner" to p.getString("owner", null), "vehicle" to p.getString("vehicle", null),
                "person" to p.getString("person", null),
                "over" to p.getString("over", null), "started_at" to p.getLong("started_at", 0), "distance_m" to p.getLong("distance_m", 0),
                "running" to running, "waiting" to waiting, "online" to online, "off" to off, "speed" to speed,
                "last_fix_ms" to if (lastFixAt == 0L) null else SystemClock.elapsedRealtime() - lastFixAt,
            )
        }

        fun forget(c: Context) {
            prefs(c).edit().clear().apply()
            file(c).delete()
            (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NOTE_OVER)
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private val net = Executors.newSingleThreadExecutor()
    private var locations: LocationManager? = null
    private var wake: PowerManager.WakeLock? = null
    private var queue = LentQueue()
    private var sending = false
    private var lastGpsAt = 0L
    private var wokeAt = 0L
    private val beat = object : Runnable {
        override fun run() {
            check()
            send()
            main.postDelayed(this, EVERY_MS)
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == ACTION_ENDED) {
            // The person ended it on the page, and the server has it already.
            close()
            forget(this)
            stopForeground(STOP_FOREGROUND_REMOVE)
            stopSelf()
            return START_NOT_STICKY
        }
        val p = prefs(this)
        if (!LentQueue.isToken(p.getString("token", null)) || p.getString("over", null) != null) {
            stopSelf()
            return START_NOT_STICKY
        }
        if (running) return START_STICKY
        try {
            channels()
            val note = note()
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) startForeground(NOTE, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION)
            else startForeground(NOTE, note)
        } catch (_: Exception) {
            // Android may refuse this from the background; opening My Bike goes on with it.
            stopSelf()
            return START_NOT_STICKY
        }
        running = true
        queue = try { LentQueue.read(file(this).takeIf { it.exists() }?.readText() ?: "") } catch (_: Exception) { LentQueue() }
        waiting = queue.size
        stayAwake()
        listen()
        main.removeCallbacks(beat)
        main.post(beat)
        // Brought back by Android if it has to stop it on the way.
        return START_STICKY
    }

    // ---------- Where the vehicle is ----------
    private fun allowed(p: String) = ActivityCompat.checkSelfPermission(this, p) == PackageManager.PERMISSION_GRANTED

    private fun listen() {
        val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager ?: return
        locations = lm
        try {
            if (allowed(Manifest.permission.ACCESS_FINE_LOCATION)) {
                lm.requestLocationUpdates(LocationManager.GPS_PROVIDER, 2000L, 0f, this, Looper.getMainLooper())
                // Answers sooner than satellites alone; used only while they are silent.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && lm.hasProvider(LocationManager.FUSED_PROVIDER)) {
                    lm.requestLocationUpdates(LocationManager.FUSED_PROVIDER, LocationRequest.Builder(2000L).setQuality(LocationRequest.QUALITY_HIGH_ACCURACY).build(), mainExecutor, this)
                }
            } else if (allowed(Manifest.permission.ACCESS_COARSE_LOCATION)) {
                lm.requestLocationUpdates(LocationManager.NETWORK_PROVIDER, 8000L, 0f, this, Looper.getMainLooper())
            }
        } catch (_: SecurityException) {
            // Taken back meanwhile; check() says that there is no location.
        } catch (_: Exception) {
        }
        check()
    }

    override fun onLocationChanged(l: Location) {
        if (!running) return
        val heard = SystemClock.elapsedRealtime()
        if (l.provider == LocationManager.GPS_PROVIDER) lastGpsAt = heard
        else if (lastGpsAt > 0 && heard - lastGpsAt < 6000L) return
        val age = (heard - l.elapsedRealtimeNanos / 1_000_000L).coerceAtLeast(0)
        val fix = LentQueue.Fix(System.currentTimeMillis() - age, l.latitude, l.longitude, if (l.hasSpeed()) l.speed.toDouble() else null, l.accuracy.toDouble())
        lastFixAt = heard
        speed = fix.speed ?: 0.0
        if (queue.add(fix)) {
            waiting = queue.size
            try { file(this).appendText(fix.line() + "\n") } catch (_: Exception) { }
        }
        if (heard - wokeAt > 30 * 60_000L) stayAwake()
    }

    override fun onProviderEnabled(provider: String) = check()
    override fun onProviderDisabled(provider: String) = check()

    @Deprecated("Deprecated in Java")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

    /** Location was switched off, or is on again: both the owner and this phone are told at once. */
    private fun check() {
        if (!running) return
        val lm = locations
        val now = lm == null || !allowed(Manifest.permission.ACCESS_COARSE_LOCATION) ||
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) !lm.isLocationEnabled else !lm.isProviderEnabled(LocationManager.GPS_PROVIDER))
        if (now == off) return
        off = now
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (now) {
            val open = PendingIntent.getActivity(this, 3, Intent(Settings.ACTION_LOCATION_SOURCE_SETTINGS).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
            nm.notify(NOTE_OFF, NotificationCompat.Builder(this, CHANNEL_LOUD).setSmallIcon(R.drawable.ic_stat_bike).setContentTitle(word("offTitle", "Turn on location"))
                .setContentText(word("offText", "This trip needs the location of your phone all the time.")).setContentIntent(open).setPriority(NotificationCompat.PRIORITY_HIGH).setOngoing(true).build())
        } else {
            nm.cancel(NOTE_OFF)
            // Listening may have been refused while it was off.
            try { lm?.removeUpdates(this) } catch (_: Exception) { }
            listen()
        }
        send()
    }

    // ---------- Telling the owner ----------
    private fun send() {
        if (sending || !running) return
        val p = prefs(this)
        val token = p.getString("token", null) ?: return
        val key = p.getString("key", null) ?: return
        val base = p.getString("base", null) ?: return
        val part = queue.batch()
        val body = LentQueue.body(key, System.currentTimeMillis(), if (off) "off" else "ok", part)
        sending = true
        net.execute {
            var code = 0
            var said: JSONObject? = null
            var c: HttpURLConnection? = null
            try {
                c = (URL("$base/api/ride/fixes").openConnection() as HttpURLConnection).apply {
                    requestMethod = "POST"
                    connectTimeout = 10_000
                    readTimeout = 15_000
                    doOutput = true
                    setRequestProperty("Content-Type", "application/json")
                    setRequestProperty("X-Ride", token)
                }
                c.outputStream.use { it.write(body.toByteArray()) }
                code = c.responseCode
                said = (if (code < 400) c.inputStream else c.errorStream)?.use { JSONObject(it.reader().readText()) }
            } catch (_: Exception) {
                // No internet, or an answer that is not ours. It is asked again.
            } finally {
                c?.disconnect()
            }
            main.post { answered(code, said, part.size) }
        }
    }

    private fun answered(code: Int, said: JSONObject?, n: Int) {
        sending = false
        if (!running) return
        online = code != 0
        when {
            code == 200 && said?.optBoolean("ok") == true -> {
                if (n > 0) {
                    queue.sent(n)
                    waiting = queue.size
                    try { file(this).writeText(queue.text()) } catch (_: Exception) { }
                }
                prefs(this).edit().putLong("distance_m", said.optLong("distance_m")).apply()
                (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTE, note())
                if (queue.size >= LentQueue.BATCH) send()
            }
            // The owner has ended it, and only the owner can.
            code == 410 && said?.optBoolean("gone") == true -> over("ended")
            code == 409 && said?.optBoolean("other") == true -> over("other")
        }
    }

    private fun over(why: String) {
        prefs(this).edit().putString("over", why).apply()
        file(this).delete()
        if (why == "ended") {
            (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).notify(NOTE_OVER,
                NotificationCompat.Builder(this, CHANNEL).setSmallIcon(R.drawable.ic_stat_bike).setContentTitle(word("overTitle", "The trip has ended"))
                    .setContentText(word("overText", "Your location is no longer sent.")).setContentIntent(open()).setAutoCancel(true).build())
        }
        close()
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    private fun close() {
        running = false
        off = false
        main.removeCallbacks(beat)
        try { locations?.removeUpdates(this) } catch (_: Exception) { }
        try { if (wake?.isHeld == true) wake?.release() } catch (_: Exception) { }
        (getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NOTE_OFF)
    }

    override fun onDestroy() {
        close()
        net.shutdown()
        super.onDestroy()
    }

    private fun stayAwake() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            if (wake == null) wake = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "MyBike::LentLock").apply { setReferenceCounted(false) }
            // Renewed while positions keep coming; lapses by itself if they stop.
            wake?.acquire(60 * 60_000L)
            wokeAt = SystemClock.elapsedRealtime()
        } catch (_: Exception) {
        }
    }

    // ---------- What this phone shows ----------
    private fun word(id: String, english: String) = prefs(this).getString("w_$id", null) ?: english

    private fun channels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        nm.createNotificationChannel(NotificationChannel(CHANNEL, word("channel", "Trip on a shared vehicle"), NotificationManager.IMPORTANCE_LOW).apply { setShowBadge(false) })
        nm.createNotificationChannel(NotificationChannel(CHANNEL_LOUD, word("offTitle", "Turn on location"), NotificationManager.IMPORTANCE_HIGH))
    }

    private fun open(): PendingIntent = PendingIntent.getActivity(this, 4, Intent(this, MainActivity::class.java).apply {
        flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
    }, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)

    private fun note(): Notification {
        val p = prefs(this)
        return NotificationCompat.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_stat_bike)
            .setContentTitle(word("title", "The owner can see this trip"))
            .setContentText(String.format(Locale.US, "%.1f km", p.getLong("distance_m", 0) / 1000.0))
            .setWhen(p.getLong("started_at", System.currentTimeMillis()))
            .setUsesChronometer(true)
            .setContentIntent(open())
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_NAVIGATION)
            .build()
    }
}
