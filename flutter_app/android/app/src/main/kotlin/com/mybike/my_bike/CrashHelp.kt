package com.mybike.my_bike

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.location.Location
import android.media.AudioAttributes
import android.media.MediaPlayer
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import android.os.VibrationEffect
import android.os.Vibrator
import android.telecom.TelecomManager
import androidx.core.app.ActivityCompat
import androidx.core.app.NotificationCompat
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import org.json.JSONObject

/**
 * Help after a crash. During a trip it listens for one (CrashMath). Then the phone rings and
 * counts down; if nobody says "I am fine", it sends all of the family the place by SMS, calls the
 * first of them and asks the server to write to them as well. It is off until the person has said who that is.
 */
object CrashHelp : SensorEventListener {
    const val FINE = "com.mybike.my_bike.action.HELP_FINE"
    const val NOW = "com.mybike.my_bike.action.HELP_NOW"
    private const val CHANNEL = "mybike_help"
    private const val NOTE = 2301
    private const val COUNT = 30
    private const val TRY_MS = 15_000L
    private const val TRY_FOR_MS = 60 * 60_000L

    enum class Step { NONE, COUNTING, TELLING, TOLD, OVER }

    @Volatile var step = Step.NONE
        private set
    @Volatile var left = 0
        private set
    @Volatile var test = false
        private set

    private val main = Handler(Looper.getMainLooper())
    private val net by lazy { Executors.newSingleThreadExecutor() }
    private var app: Context? = null
    private var math: CrashMath? = null
    private var sound: MediaPlayer? = null
    private var wake: PowerManager.WakeLock? = null
    private var where: Location? = null
    private var happenedAt = 0L
    private var beganAt = 0L

    private fun prefs(c: Context) = c.getSharedPreferences("help", Context.MODE_PRIVATE)
    fun word(c: Context, id: String, english: String) = prefs(c).getString("w_$id", null) ?: english
    fun on(c: Context) = prefs(c).getBoolean("on", false)

    /** Null forgets everything, for signing out. */
    fun set(c: Context, what: Map<*, *>?) {
        val e = prefs(c).edit().clear()
        if (what != null) {
            e.putBoolean("on", what["on"] == true)
            for (k in listOf("key", "base", "phone", "who")) e.putString(k, what[k] as? String)
            e.putString("phones", (what["phones"] as? List<*>)?.joinToString("\n"))
            for ((k, v) in what["words"] as? Map<*, *> ?: emptyMap<Any, Any>()) e.putString("w_$k", v.toString())
        }
        e.apply()
        if (what?.get("on") != true) unwatch()
    }

    fun state(c: Context): Map<String, Any?> {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        return mapOf(
            "on" to on(c),
            "step" to step.name,
            "left" to left,
            "seen" to HelpActivity.seen,
            "sensor" to (sensor(c) != null),
            "may_call" to mayCall(c),
            "can_sms" to HelpSms.can(c),
            "may_sms" to HelpSms.may(c),
            "sms_busy" to HelpSms.busy,
            "sms_ok" to HelpSms.ok,
            "sms_failed" to HelpSms.failed,
            "may_show" to (Build.VERSION.SDK_INT < 34 || nm.canUseFullScreenIntent()),
        )
    }

    private fun mayCall(c: Context) = ActivityCompat.checkSelfPermission(c, Manifest.permission.CALL_PHONE) == PackageManager.PERMISSION_GRANTED

    private fun sensor(c: Context) = (c.getSystemService(Context.SENSOR_SERVICE) as? SensorManager)
        ?.getDefaultSensor(Sensor.TYPE_ACCELEROMETER)?.takeIf { CrashMath.fits(it.maximumRange.toDouble()) }

    // ---------- Listening, during a trip ----------
    fun watch(c: Context) {
        if (math != null || !on(c)) return
        val s = sensor(c) ?: return
        app = c.applicationContext
        math = CrashMath(s.maximumRange.toDouble())
        (c.getSystemService(Context.SENSOR_SERVICE) as SensorManager).registerListener(this, s, 20_000, main)
    }

    fun unwatch() {
        math = null
        (app?.getSystemService(Context.SENSOR_SERVICE) as? SensorManager)?.unregisterListener(this)
    }

    fun moved(l: Location) {
        if (math == null) return
        if (l.hasSpeed()) math?.speed(SystemClock.elapsedRealtime(), l.speed.toDouble())
        // Where the crash was, not where an ambulance has gone to since.
        if (step != Step.TELLING && l.accuracy <= 100f) where = l
    }

    override fun onAccuracyChanged(s: Sensor?, accuracy: Int) {}
    override fun onSensorChanged(e: SensorEvent) {
        val m = math ?: return
        if (m.shake(SystemClock.elapsedRealtime(), e.values[0].toDouble(), e.values[1].toDouble(), e.values[2].toDouble())) app?.let { begin(it, false) }
    }

    // ---------- Counting down ----------
    private val tick = object : Runnable {
        override fun run() {
            val c = app ?: return
            if (step != Step.COUNTING) return
            left = (COUNT - (SystemClock.elapsedRealtime() - beganAt) / 1000).toInt().coerceAtLeast(0)
            if (left == 0) call(c) else {
                note(c)
                main.postDelayed(this, 1000)
            }
        }
    }

    fun begin(c0: Context, forTest: Boolean) {
        if (step == Step.COUNTING || step == Step.TELLING) return
        val c = c0.applicationContext
        app = c
        test = forTest
        step = Step.COUNTING
        left = COUNT
        beganAt = SystemClock.elapsedRealtime()
        happenedAt = System.currentTimeMillis()
        stayAwake(c, 3 * 60_000L)
        ring(c)
        note(c)
        // Allowed while My Bike is on the screen; otherwise the notification opens it.
        try { c.startActivity(screen(c)) } catch (_: Exception) { }
        main.removeCallbacks(tick)
        main.postDelayed(tick, 1000)
    }

    /** "I am fine", at any moment. Whoever has been told is told this too. */
    fun fine(c0: Context) {
        val c = c0.applicationContext
        val told = !test && (step == Step.TELLING || step == Step.TOLD)
        main.removeCallbacks(tick)
        quiet()
        step = Step.OVER
        (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NOTE)
        // Whoever has no message yet gets none; the others hear that all is well.
        if (!test) HelpSms.stop()
        if (told) {
            tell(c, "fine", SystemClock.elapsedRealtime())
            if (HelpSms.ok > 0) sms(c, "smsFine", null) {}
        }
    }

    // ---------- Getting help ----------
    fun call(c0: Context) {
        val c = c0.applicationContext
        if (step != Step.COUNTING) return
        main.removeCallbacks(tick)
        quiet()
        if (test) {
            step = Step.OVER
            (c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NOTE)
            return
        }
        step = Step.TELLING
        stayAwake(c, TRY_FOR_MS)
        note(c)
        tell(c, "crash", SystemClock.elapsedRealtime())
        sms(c, "smsCrash", where) { went ->
            if (went && step == Step.TELLING) {
                step = Step.TOLD
                note(c)
            }
        }
        phone(c)
    }

    private fun sms(c: Context, words: String, at: Location?, then: (Boolean) -> Unit) {
        val to = prefs(c).getString("phones", null)?.split("\n")?.filter { it.isNotBlank() } ?: return
        val said = prefs(c).getString("w_$words", null) ?: return
        HelpSms.send(c, to, HelpSms.text(said, at?.latitude, at?.longitude), then)
    }

    /** So that the family knows the message, and the person that it works. */
    fun trySms(c: Context) {
        if (step != Step.COUNTING && step != Step.TELLING) sms(c, "smsTest", null) {}
    }

    @SuppressLint("MissingPermission")
    private fun phone(c: Context) {
        val number = prefs(c).getString("phone", null) ?: return
        if (!mayCall(c)) return
        try {
            // Works from the background and with the phone locked.
            (c.getSystemService(Context.TELECOM_SERVICE) as TelecomManager).placeCall(Uri.fromParts("tel", number, null), Bundle().apply {
                putBoolean(TelecomManager.EXTRA_START_CALL_WITH_SPEAKERPHONE, true)
            })
        } catch (_: SecurityException) {
        } catch (_: Exception) {
        }
    }

    /** Asked again until there is an answer, because a crash can be where there is no internet. */
    private fun tell(c: Context, kind: String, since: Long) {
        val p = prefs(c)
        val key = p.getString("key", null) ?: return
        val base = p.getString("base", null) ?: return
        // Said to be fine before anyone could be told: nobody needs to know.
        if (kind == "crash" && step != Step.TELLING) return
        val l = where
        val body = JSONObject().put("kind", kind).put("now", System.currentTimeMillis()).put("at", if (kind == "crash") happenedAt else System.currentTimeMillis())
        if (l != null) body.put("lat", l.latitude).put("lng", l.longitude)
        net.execute {
            val code = send("$base/api/help/now", key, body.toString())
            main.post {
                if (code == 200) {
                    if (kind == "crash" && step == Step.TELLING) {
                        step = Step.TOLD
                        note(c)
                    }
                } else if (code !in 400..499 && SystemClock.elapsedRealtime() - since < TRY_FOR_MS) {
                    main.postDelayed({ tell(c, kind, since) }, TRY_MS)
                }
            }
        }
    }

    private fun send(url: String, key: String, body: String): Int {
        var c: HttpURLConnection? = null
        return try {
            c = (URL(url).openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 10_000
                readTimeout = 25_000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("X-Help", key)
            }
            c.outputStream.use { it.write(body.toByteArray()) }
            c.responseCode
        } catch (_: Exception) {
            0
        } finally {
            c?.disconnect()
        }
    }

    // ---------- What the phone does meanwhile ----------
    private fun ring(c: Context) {
        try {
            val a = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_ALARM).setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION).build()
            sound = MediaPlayer().apply {
                setAudioAttributes(a)
                setDataSource(c, RingtoneManager.getActualDefaultRingtoneUri(c, RingtoneManager.TYPE_ALARM) ?: RingtoneManager.getDefaultUri(RingtoneManager.TYPE_RINGTONE))
                isLooping = true
                prepare()
                start()
            }
        } catch (_: Exception) {
            // No such sound on this phone; it still shakes.
        }
        try {
            @Suppress("DEPRECATION")
            val v = c.getSystemService(Context.VIBRATOR_SERVICE) as Vibrator
            val how = longArrayOf(0, 700, 400)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) v.vibrate(VibrationEffect.createWaveform(how, 0)) else @Suppress("DEPRECATION") v.vibrate(how, 0)
        } catch (_: Exception) {
        }
    }

    private fun quiet() {
        try { sound?.release() } catch (_: Exception) { }
        sound = null
        try {
            @Suppress("DEPRECATION")
            (app?.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator)?.cancel()
        } catch (_: Exception) {
        }
    }

    private fun stayAwake(c: Context, ms: Long) {
        try {
            if (wake == null) wake = (c.getSystemService(Context.POWER_SERVICE) as PowerManager).newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "MyBike::Help").apply { setReferenceCounted(false) }
            wake?.acquire(ms)
        } catch (_: Exception) {
        }
    }

    private fun screen(c: Context) = Intent(c, HelpActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)

    private fun note(c: Context) {
        val nm = c.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            nm.createNotificationChannel(NotificationChannel(CHANNEL, word(c, "title", "Help after a crash"), NotificationManager.IMPORTANCE_HIGH).apply {
                // It rings by itself, also when the phone is on silent.
                setSound(null, null)
                enableVibration(false)
                lockscreenVisibility = NotificationCompat.VISIBILITY_PUBLIC
            })
        }
        fun press(action: String, n: Int) = PendingIntent.getBroadcast(c, n, Intent(c, HelpReceiver::class.java).setAction(action), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(c, 51, screen(c), PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val counting = step == Step.COUNTING
        val b = NotificationCompat.Builder(c, CHANNEL).setSmallIcon(R.drawable.ic_stat_bike)
            .setContentTitle(word(c, if (counting) "ask" else if (step == Step.TOLD) "told" else "telling", if (counting) "Are you all right?" else "Telling your family"))
            .setContentText(if (counting) word(c, "in", "Help is called in {} seconds").replace("{}", "$left") else word(c, "stay", "Tap here if you are fine."))
            .setPriority(NotificationCompat.PRIORITY_MAX).setCategory(NotificationCompat.CATEGORY_ALARM).setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setOngoing(true).setOnlyAlertOnce(true).setContentIntent(open)
            .addAction(0, word(c, "fine", "I am fine"), press(FINE, 52))
        if (counting) b.setFullScreenIntent(open, true).addAction(0, word(c, "now", "Call for help now"), press(NOW, 53))
        nm.notify(NOTE, b.build())
    }
}

/** The two buttons in the notification. */
class HelpReceiver : BroadcastReceiver() {
    override fun onReceive(c: Context, intent: Intent) {
        when (intent.action) {
            CrashHelp.FINE -> CrashHelp.fine(c)
            CrashHelp.NOW -> CrashHelp.call(c)
            HelpSms.SENT -> HelpSms.heard(intent.getIntExtra("round", 0), resultCode)
        }
    }
}
