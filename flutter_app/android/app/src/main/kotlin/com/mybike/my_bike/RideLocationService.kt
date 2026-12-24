package com.mybike.my_bike

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.location.Location
import android.location.LocationListener
import android.location.LocationManager
import android.location.LocationRequest
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import java.io.File
import java.util.Locale

/**
 * Foreground location service for deliberate, user-started My Bike rides.
 * Never starts on boot, login, movement, update, or route planning.
 * Uses Android's LocationManager directly so GPS recording works offline with zero Play Services dependency.
 */
class RideLocationService : Service(), LocationListener {

    companion object {
        const val CHANNEL_ID = "mybike_active_ride"
        const val NOTIFICATION_ID = 2001

        const val ACTION_START = "com.mybike.my_bike.action.START_RIDE_GPS"
        const val ACTION_PAUSE = "com.mybike.my_bike.action.PAUSE_RIDE_GPS"
        const val ACTION_RESUME = "com.mybike.my_bike.action.RESUME_RIDE_GPS"
        const val ACTION_STOP = "com.mybike.my_bike.action.STOP_RIDE_GPS"
        const val ACTION_UPDATE_TEXT = "com.mybike.my_bike.action.UPDATE_TEXT"

        const val EXTRA_RIDE_ID = "ride_id"
        const val EXTRA_DISTANCE_M = "distance_m"
        const val EXTRA_ELAPSED_SEC = "elapsed_sec"
        const val EXTRA_PAUSED = "paused"

        private const val PREFS = "ride_service"
        private const val WORDS = "ride_words"

        /** The notification's words in the language of the app, by their English text. */
        fun setWords(context: Context, words: Map<*, *>) {
            val edit = context.getSharedPreferences(WORDS, Context.MODE_PRIVATE).edit()
            for ((english, said) in words) edit.putString(english.toString(), said.toString())
            edit.apply()
        }

        /** Every fix of a ride, one line each: time, mono, lat, lng, accuracy, speed, bearing. */
        fun fixLog(context: Context, rideId: String): File =
            File(context.filesDir, "fixes_${rideId.replace(Regex("[^A-Za-z0-9_-]"), "")}.csv")

        /** Fixes after [afterMs], so the app can catch up on what it missed while closed. */
        fun readFixes(context: Context, rideId: String, afterMs: Long): List<Map<String, Any?>> {
            val file = fixLog(context, rideId)
            if (!file.exists()) return emptyList()
            return file.readLines().mapNotNull { line ->
                val f = line.split(",")
                val time = f.getOrNull(0)?.toLongOrNull()
                if (f.size < 7 || time == null || time <= afterMs) null
                else mapOf(
                    "type" to "fix",
                    "ride_id" to rideId,
                    "time_ms" to time,
                    "mono_ms" to f[1].toLongOrNull(),
                    "lat" to f[2].toDoubleOrNull(),
                    "lng" to f[3].toDoubleOrNull(),
                    "accuracy" to f[4].toDoubleOrNull(),
                    "speed" to f[5].toDoubleOrNull(),
                    "bearing" to f[6].toDoubleOrNull(),
                )
            }
        }

        @Volatile
        var isRunning: Boolean = false
        @Volatile
        var isPaused: Boolean = false
        @Volatile
        var activeRideId: String? = null

        var eventListener: ((Map<String, Any?>) -> Unit)? = null
    }

    private var locationManager: LocationManager? = null
    private var wakeLock: PowerManager.WakeLock? = null
    private var displayDistanceM: Long = 0
    private var displayElapsedSec: Long = 0
    private var lastUpdateMs: Long = 0
    private var wakeLockAtMs: Long = 0
    private var lastShown: Location? = null
    private var lastGpsAtMs: Long = 0

    override fun onCreate() {
        super.onCreate()
        locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            null -> if (!restoreAfterKill()) {
                stopSelf()
                return START_NOT_STICKY
            }
            ACTION_START -> {
                activeRideId = intent.getStringExtra(EXTRA_RIDE_ID)
                isRunning = true
                isPaused = false
                displayDistanceM = intent.getLongExtra(EXTRA_DISTANCE_M, 0L)
                displayElapsedSec = intent.getLongExtra(EXTRA_ELAPSED_SEC, 0L)
                startInForeground()
                acquireWakeLock()
                stopUpdates()
                beginUpdates()
                rememberRide()
                emitEvent("state", mapOf("state" to "recording", "ride_id" to activeRideId))
            }
            ACTION_PAUSE -> {
                isPaused = true
                stopUpdates()
                rememberRide()
                updateNotification()
                emitEvent("state", mapOf("state" to "paused", "ride_id" to activeRideId))
            }
            ACTION_RESUME -> {
                if (isRunning) {
                    isPaused = false
                    beginUpdates()
                    rememberRide()
                    updateNotification()
                    emitEvent("state", mapOf("state" to "recording", "ride_id" to activeRideId))
                }
            }
            ACTION_UPDATE_TEXT -> {
                displayDistanceM = intent.getLongExtra(EXTRA_DISTANCE_M, displayDistanceM)
                displayElapsedSec = intent.getLongExtra(EXTRA_ELAPSED_SEC, displayElapsedSec)
                if (intent.hasExtra(EXTRA_PAUSED)) {
                    isPaused = intent.getBooleanExtra(EXTRA_PAUSED, isPaused)
                }
                if (isRunning) updateNotification()
            }
            ACTION_STOP -> {
                shutdownService()
            }
        }
        // Ask Android to bring the service back if it has to kill it mid-ride.
        return if (isRunning) START_STICKY else START_NOT_STICKY
    }

    private fun rememberRide() {
        getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit()
            .putString("ride_id", activeRideId)
            .putBoolean("paused", isPaused)
            .putLong("started_at", System.currentTimeMillis() - displayElapsedSec * 1000)
            .apply()
    }

    /** Continues the ride that was being recorded when Android killed the process. */
    private fun restoreAfterKill(): Boolean {
        val prefs = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val rideId = prefs.getString("ride_id", null) ?: return false
        return try {
            activeRideId = rideId
            isPaused = prefs.getBoolean("paused", false)
            displayElapsedSec = (System.currentTimeMillis() - prefs.getLong("started_at", System.currentTimeMillis())) / 1000
            isRunning = true
            startInForeground()
            acquireWakeLock()
            if (!isPaused) beginUpdates()
            true
        } catch (_: Exception) {
            // Android may refuse a location service started from the background.
            isRunning = false
            activeRideId = null
            false
        }
    }

    private fun startInForeground() {
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(
                NOTIFICATION_ID,
                notification,
                ServiceInfo.FOREGROUND_SERVICE_TYPE_LOCATION,
            )
        } else {
            startForeground(NOTIFICATION_ID, notification)
        }
    }

    private fun beginUpdates() {
        CrashHelp.watch(this)
        val lm = locationManager ?: return
        val hasFine = ActivityCompat.checkSelfPermission(
            this, Manifest.permission.ACCESS_FINE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED
        val hasCoarse = ActivityCompat.checkSelfPermission(
            this, Manifest.permission.ACCESS_COARSE_LOCATION
        ) == PackageManager.PERMISSION_GRANTED

        if (!hasFine && !hasCoarse) {
            emitEvent("permission_denied", mapOf("ride_id" to activeRideId))
            return
        }

        try {
            if (hasFine) {
                // Satellites only. Guesses from phone masts and Wi-Fi are tens of metres off; mixed
                // in, they made a good signal look weak and pushed real fixes out of order.
                // Fixes also arrive while standing still, so a red light is not seen as a lost signal.
                lm.requestLocationUpdates(
                    LocationManager.GPS_PROVIDER,
                    1000L,
                    0f,
                    this,
                    Looper.getMainLooper(),
                )
                // The phone's combined position answers sooner than satellites alone. It is used
                // only while they are silent: at the start, or between tall buildings.
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                    lm.hasProvider(LocationManager.FUSED_PROVIDER)
                ) {
                    lm.requestLocationUpdates(
                        LocationManager.FUSED_PROVIDER,
                        LocationRequest.Builder(1000L)
                            .setQuality(LocationRequest.QUALITY_HIGH_ACCURACY)
                            .build(),
                        mainExecutor,
                        this,
                    )
                }
            } else {
                // The rider allowed only an approximate location.
                lm.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    8000L,
                    0f,
                    this,
                    Looper.getMainLooper(),
                )
            }
        } catch (se: SecurityException) {
            emitEvent("permission_denied", mapOf("ride_id" to activeRideId))
        } catch (_: Exception) {
            emitEvent("provider_error", mapOf("ride_id" to activeRideId))
        }
    }

    private fun stopUpdates() {
        CrashHelp.unwatch()
        try {
            locationManager?.removeUpdates(this)
        } catch (_: Exception) {
        }
    }

    private fun shutdownService() {
        stopUpdates()
        releaseWakeLock()
        isRunning = false
        isPaused = false
        val endedRideId = activeRideId
        activeRideId = null
        lastShown = null
        lastGpsAtMs = 0
        getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
        emitEvent("state", mapOf("state" to "stopped", "ride_id" to endedRideId))
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onLocationChanged(location: Location) {
        if (!isRunning || isPaused) return
        val heard = SystemClock.elapsedRealtime()
        if (location.provider == LocationManager.GPS_PROVIDER) {
            lastGpsAtMs = heard
        } else if (lastGpsAtMs > 0 && heard - lastGpsAtMs < 6000L) {
            return
        }
        val monoMs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.JELLY_BEAN_MR1) {
            location.elapsedRealtimeNanos / 1_000_000L
        } else {
            SystemClock.elapsedRealtime()
        }
        val payload = hashMapOf<String, Any?>(
            "type" to "fix",
            "ride_id" to activeRideId,
            "lat" to location.latitude,
            "lng" to location.longitude,
            "accuracy" to location.accuracy.toDouble(),
            "speed" to if (location.hasSpeed()) location.speed.toDouble() else null,
            "bearing" to if (location.hasBearing()) location.bearing.toDouble() else null,
            "time_ms" to location.time,
            "mono_ms" to monoMs,
            "provider" to location.provider,
        )
        saveFix(location, monoMs)
        CrashHelp.moved(location)
        val listener = eventListener
        if (listener != null) listener.invoke(payload) else showOwnDistance(location)

        val now = SystemClock.elapsedRealtime()
        if (now - wakeLockAtMs > 30 * 60 * 1000L) acquireWakeLock()
        if (now - lastUpdateMs > 5000L) {
            lastUpdateMs = now
            updateNotification()
        }
    }

    /** Written before anything else, so no fix depends on the app being open. */
    private fun saveFix(l: Location, monoMs: Long) {
        val rideId = activeRideId ?: return
        try {
            fixLog(this, rideId).appendText(
                listOf(
                    l.time, monoMs, l.latitude, l.longitude, l.accuracy,
                    if (l.hasSpeed()) l.speed else "", if (l.hasBearing()) l.bearing else "",
                ).joinToString(",") + "\n"
            )
        } catch (_: Exception) {
        }
    }

    /** Keeps the notification moving while the app itself is closed. */
    private fun showOwnDistance(l: Location) {
        if (l.accuracy > 35f) return
        val prev = lastShown
        val moved = prev?.distanceTo(l) ?: 0f
        if (prev == null || moved > 12f) {
            if (moved < 2000f) displayDistanceM += moved.toLong()
            lastShown = l
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onStatusChanged(provider: String?, status: Int, extras: Bundle?) {}

    override fun onProviderEnabled(provider: String) {
        emitEvent("provider_enabled", mapOf("provider" to provider))
    }

    override fun onProviderDisabled(provider: String) {
        emitEvent("provider_disabled", mapOf("provider" to provider))
    }

    private fun emitEvent(type: String, extra: Map<String, Any?>) {
        val m = HashMap<String, Any?>(extra)
        m["type"] = type
        eventListener?.invoke(m)
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(
                CHANNEL_ID,
                "Active Ride Tracking",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = "Shows live ride time and distance while you are recording a ride."
                setShowBadge(false)
            }
            nm.createNotificationChannel(ch)
        }
    }

    private fun word(english: String): String =
        getSharedPreferences(WORDS, Context.MODE_PRIVATE).getString(english, null) ?: english

    private fun buildNotification(): Notification {
        val launchIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val contentPending = PendingIntent.getActivity(
            this,
            0,
            launchIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val kmStr = String.format(Locale.US, "%.2f km", displayDistanceM / 1000.0)
        val title = "My Bike · " + word(if (isPaused) "Ride paused" else "Recording ride")
        val startedAt = getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            .getLong("started_at", System.currentTimeMillis() - displayElapsedSec * 1000)

        val toggleIntent = Intent(this, RideLocationService::class.java).apply {
            action = if (isPaused) ACTION_RESUME else ACTION_PAUSE
        }
        val togglePending = PendingIntent.getService(
            this,
            1,
            toggleIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        // Ending needs a look at the trip, so it opens the app on that page.
        val stopIntent = Intent(this, MainActivity::class.java).apply {
            action = MainActivity.ACTION_END_RIDE
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val stopPending = PendingIntent.getActivity(
            this,
            2,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val toggleLabel = word(if (isPaused) "Resume" else "Pause")
        val endLabel = word("End")

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_bike)
            .setContentTitle(title)
            .setContentText(kmStr)
            .setWhen(startedAt)
            .setShowWhen(!isPaused)
            .setUsesChronometer(!isPaused)
            .setContentIntent(contentPending)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_NAVIGATION)
            .addAction(0, toggleLabel, togglePending)
            .addAction(0, endLabel, stopPending)
            .build()
    }

    private fun updateNotification() {
        val nm = getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager ?: return
        nm.notify(NOTIFICATION_ID, buildNotification())
    }

    private fun acquireWakeLock() {
        try {
            val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
            if (wakeLock == null) {
                wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "MyBike::RideGpsLock")
                    .apply { setReferenceCounted(false) }
            }
            // Renewed while fixes keep coming; lapses by itself if they stop.
            wakeLock?.acquire(60 * 60 * 1000L)
            wakeLockAtMs = SystemClock.elapsedRealtime()
        } catch (_: Exception) {
        }
    }

    private fun releaseWakeLock() {
        try {
            if (wakeLock?.isHeld == true) wakeLock?.release()
        } catch (_: Exception) {
        }
    }

    override fun onDestroy() {
        stopUpdates()
        releaseWakeLock()
        isRunning = false
        isPaused = false
        super.onDestroy()
    }

    override fun onBind(intent: Intent?): IBinder? = null
}
