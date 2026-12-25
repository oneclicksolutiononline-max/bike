package com.mybike.my_bike

import android.Manifest
import android.app.Activity
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.telephony.SmsManager
import android.telephony.SubscriptionManager
import androidx.core.app.ActivityCompat

/**
 * Text messages to the family after a crash, from the SIM of this phone. They need no internet
 * and cost what the person's own plan says. One goes after the other: while there is no network
 * only the first is tried again, because Android lets an app send only about thirty in half an hour.
 */
object HelpSms {
    const val SENT = "com.mybike.my_bike.action.HELP_SMS"

    /** What to do after a message: it went out, wait for the network, or go on with the next person. */
    enum class Next { DONE, AGAIN, OTHER }

    /** How long to wait before each new try without a network, together about forty minutes. */
    val WAITS = longArrayOf(20_000, 40_000, 80_000, 160_000, 300_000, 600_000, 600_000, 600_000)
    private const val NO_WORD_MS = 90_000L

    fun after(code: Int, tries: Int): Next = when (code) {
        Activity.RESULT_OK -> Next.DONE
        // Aeroplane mode, no network here, or it broke off on the way.
        SmsManager.RESULT_ERROR_RADIO_OFF, SmsManager.RESULT_ERROR_NO_SERVICE, SmsManager.RESULT_ERROR_NULL_PDU, NO_WORD ->
            if (tries <= WAITS.size) Next.AGAIN else Next.OTHER
        // No credit, or a number that cannot be reached: once more, then the next person.
        else -> if (tries <= 1) Next.AGAIN else Next.OTHER
    }

    /** The words, and where it was as a link that every phone opens. */
    fun text(words: String, lat: Double?, lng: Double?): String =
        if (lat == null || lng == null) words else "$words\nhttps://maps.google.com/?q=%.6f,%.6f".format(java.util.Locale.US, lat, lng)

    private const val NO_WORD = -77
    private val main by lazy { Handler(Looper.getMainLooper()) }
    private var app: Context? = null
    private var left = ArrayDeque<String>()
    private var words = ""
    private var round = 0
    private var tries = 0
    private var waiting = 0
    private var each: ((Boolean) -> Unit)? = null
    var ok = 0
        private set
    var failed = 0
        private set
    val busy get() = left.isNotEmpty()

    fun can(c: Context) = c.packageManager.hasSystemFeature(PackageManager.FEATURE_TELEPHONY)
    fun may(c: Context) = ActivityCompat.checkSelfPermission(c, Manifest.permission.SEND_SMS) == PackageManager.PERMISSION_GRANTED

    /** Starts anew with [text] to all [numbers]; [then] hears of each whether it went out. */
    fun send(c: Context, numbers: List<String>, text: String, then: (Boolean) -> Unit) {
        stop()
        if (!can(c) || !may(c)) return
        app = c.applicationContext
        left = ArrayDeque(numbers.distinct())
        words = text
        each = then
        ok = 0
        failed = 0
        tries = 0
        next()
    }

    fun stop() {
        round++
        main.removeCallbacksAndMessages(null)
        left.clear()
        each = null
    }

    private fun manager(c: Context): SmsManager {
        // With two SIMs and no choice made for messages, the one for calls.
        val id = listOf(SubscriptionManager.getDefaultSmsSubscriptionId(), SubscriptionManager.getDefaultVoiceSubscriptionId(), SubscriptionManager.getDefaultSubscriptionId())
            .firstOrNull { it != SubscriptionManager.INVALID_SUBSCRIPTION_ID }
        @Suppress("DEPRECATION")
        val m = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) c.getSystemService(SmsManager::class.java) else SmsManager.getDefault()
        @Suppress("DEPRECATION")
        return when {
            id == null -> m
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.S -> m.createForSubscriptionId(id)
            else -> SmsManager.getSmsManagerForSubscriptionId(id)
        }
    }

    private fun next() {
        val c = app ?: return
        val to = left.firstOrNull() ?: return
        val now = ++round
        tries++
        try {
            val m = manager(c)
            val parts = m.divideMessage(words)
            waiting = parts.size
            val sent = ArrayList(parts.indices.map {
                PendingIntent.getBroadcast(
                    c, 60 + it,
                    Intent(c, HelpReceiver::class.java).setAction(SENT).setData(Uri.parse("mybike:sms/$now/$it")).putExtra("round", now),
                    PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
                )
            })
            m.sendMultipartTextMessage(to, null, parts, sent, null)
            main.postDelayed({ if (round == now) decide(NO_WORD) }, NO_WORD_MS)
        } catch (_: Exception) {
            decide(NO_WORD)
        }
    }

    /** Android's word about one part of the message that was sent last. */
    fun heard(ofRound: Int, code: Int) {
        if (ofRound != round || left.isEmpty()) return
        if (code == Activity.RESULT_OK && --waiting > 0) return
        decide(code)
    }

    private fun decide(code: Int) {
        round++
        main.removeCallbacksAndMessages(null)
        when (after(code, tries)) {
            Next.AGAIN -> main.postDelayed({ next() }, WAITS[(tries - 1).coerceAtMost(WAITS.size - 1)])
            Next.DONE -> over(true)
            Next.OTHER -> over(false)
        }
    }

    private fun over(went: Boolean) {
        left.removeFirstOrNull()
        tries = 0
        if (went) ok++ else failed++
        each?.invoke(went)
        next()
    }
}
