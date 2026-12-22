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
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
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

    override fun onCreate() {
        super.onCreate()
        locationManager = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
        createChannel()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_START -> {
                activeRideId = intent.getStringExtra(EXTRA_RIDE_ID)
                isRunning = true
                isPaused = false
                displayDistanceM = intent.getLongExtra(EXTRA_DISTANCE_M, 0L)
                displayElapsedSec = intent.getLongExtra(EXTRA_ELAPSED_SEC, 0L)
                startInForeground()
                acquireWakeLock()
                beginUpdates()
                emitEvent("state", mapOf("state" to "recording", "ride_id" to activeRideId))
            }
            ACTION_PAUSE -> {
                isPaused = true
                stopUpdates()
                updateNotification()
                emitEvent("state", mapOf("state" to "paused", "ride_id" to activeRideId))
            }
            ACTION_RESUME -> {
                if (isRunning) {
                    isPaused = false
                    beginUpdates()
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
        return START_NOT_STICKY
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
            if (hasFine && lm.isProviderEnabled(LocationManager.GPS_PROVIDER)) {
                // Adaptive baseline: 2.5s / 3m while moving; Flutter layer filters stationary drift.
                lm.requestLocationUpdates(
                    LocationManager.GPS_PROVIDER,
                    2500L,
                    3f,
                    this,
                    Looper.getMainLooper(),
                )
            }
            if (lm.isProviderEnabled(LocationManager.NETWORK_PROVIDER)) {
                lm.requestLocationUpdates(
                    LocationManager.NETWORK_PROVIDER,
                    8000L,
                    15f,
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
        emitEvent("state", mapOf("state" to "stopped", "ride_id" to endedRideId))
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onLocationChanged(location: Location) {
        if (!isRunning || isPaused) return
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
        eventListener?.invoke(payload)

        val now = SystemClock.elapsedRealtime()
        if (now - lastUpdateMs > 5000L) {
            lastUpdateMs = now
            updateNotification()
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

    private fun isMarathi(): Boolean {
        val prefs = getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val lang = prefs.getString("flutter.mb_lang", "mr") ?: "mr"
        return lang != "en"
    }

    private fun createChannel() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val mr = isMarathi()
            val nm = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            val ch = NotificationChannel(
                CHANNEL_ID,
                if (mr) "सुरू असलेली फेरी ट्रॅकिंग" else "Active Ride Tracking",
                NotificationManager.IMPORTANCE_LOW,
            ).apply {
                description = if (mr) {
                    "फेरी सुरू असताना थेट अंतर आणि वेळ दाखवते."
                } else {
                    "Shows live ride time and distance while you are recording a ride."
                }
                setShowBadge(false)
            }
            nm.createNotificationChannel(ch)
        }
    }

    private fun buildNotification(): Notification {
        val mr = isMarathi()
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
        val mins = displayElapsedSec / 60
        val secs = displayElapsedSec % 60
        val timeStr = String.format(Locale.US, "%d:%02d", mins, secs)
        val title = if (mr) {
            if (isPaused) "माझी बाईक · फेरी थांबवली" else "माझी बाईक · फेरी सुरू आहे"
        } else {
            if (isPaused) "My Bike · Ride paused" else "My Bike · Recording ride"
        }
        val body = "$kmStr · $timeStr"

        val toggleIntent = Intent(this, RideLocationService::class.java).apply {
            action = if (isPaused) ACTION_RESUME else ACTION_PAUSE
        }
        val togglePending = PendingIntent.getService(
            this,
            1,
            toggleIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val stopIntent = Intent(this, RideLocationService::class.java).apply {
            action = ACTION_STOP
        }
        val stopPending = PendingIntent.getService(
            this,
            2,
            stopIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )

        val toggleLabel = if (mr) {
            if (isPaused) "पुन्हा सुरू" else "थांबा"
        } else {
            if (isPaused) "Resume" else "Pause"
        }
        val endLabel = if (mr) "बंद करा" else "End"

        return NotificationCompat.Builder(this, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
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
            }
            if (wakeLock?.isHeld == false) {
                wakeLock?.acquire(6 * 60 * 60 * 1000L) // bounded 6-hour safety cap
            }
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
