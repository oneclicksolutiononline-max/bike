package com.mybike.my_bike

import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.min
import kotlin.math.sqrt

/**
 * Whether a trip has ended in a crash. One sign alone means nothing: a pothole is a hard knock and
 * a red light is a stop. All of it has to come together: riding, a hard knock, standing within a
 * few seconds, the phone lying another way than before, and then nobody moving it. No Android in here.
 */
class CrashMath(maxRange: Double) {
    companion object {
        const val G = 9.81
        /** A sensor that cannot feel a hard knock is of no use. */
        fun fits(maxRange: Double) = maxRange >= 3.8 * G

        private const val RIDING = 7.0
        private const val ROLLING = 3.0
        private const val STOP_MS = 8_000L
        private const val CALM_SECONDS = 10
        private const val GIVE_UP_MS = 90_000L
        private const val TURNED = 40.0
    }

    private val hard = min(4 * G, maxRange * 0.97)
    private var fastAt = -1L
    private val lies = DoubleArray(3)
    private var known = false
    private var lastAt = 0L

    private var knockAt = -1L
    private var peak = 0.0
    private val lay = DoubleArray(3)
    private var second = 0L
    private var count = 0
    private var moved = 0
    private var calm = 0

    fun speed(atMs: Long, mps: Double) {
        if (mps >= RIDING) fastAt = atMs
        // Still on the way: it was only a bad road.
        if (knockAt >= 0 && atMs - knockAt > STOP_MS && mps > ROLLING) knockAt = -1
    }

    /** One reading of the acceleration, gravity included. True when it was a crash; then it starts anew. */
    fun shake(atMs: Long, x: Double, y: Double, z: Double): Boolean {
        val all = sqrt(x * x + y * y + z * z)
        if (all >= hard) {
            if (knockAt < 0 && known && fastAt >= 0 && atMs - fastAt <= 6_000L) {
                knockAt = atMs
                peak = all
                lies.copyInto(lay)
                second = 0
                calm = 0
                count = 0
                moved = 0
            } else if (knockAt >= 0 && atMs - knockAt < STOP_MS) {
                peak = maxOf(peak, all)
            }
        }
        // Which way is down, over about a second, whatever the rate of the sensor.
        val part = if (known) ((atMs - lastAt) / 1000.0).coerceIn(0.0, 1.0) else 1.0
        lastAt = atMs
        known = true
        lies[0] += (x - lies[0]) * part
        lies[1] += (y - lies[1]) * part
        lies[2] += (z - lies[2]) * part
        if (knockAt < 0) return false

        val since = atMs - knockAt
        if (since > GIVE_UP_MS) {
            knockAt = -1
            return false
        }
        if (since < STOP_MS) return false
        val now = since / 1000
        if (now != second) {
            if (count > 0) calm = if (moved * 10 <= count) calm + 1 else 0
            second = now
            count = 0
            moved = 0
        }
        count++
        if (abs(all - G) > 1.5) moved++
        if (calm < CALM_SECONDS) return false
        knockAt = -1
        return turned() >= TURNED || peak >= 9 * G
    }

    private fun turned(): Double {
        fun len(v: DoubleArray) = sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
        val n = len(lay) * len(lies)
        if (n < 1) return 0.0
        return Math.toDegrees(acos(((lay[0] * lies[0] + lay[1] * lies[1] + lay[2] * lies[2]) / n).coerceIn(-1.0, 1.0)))
    }
}
