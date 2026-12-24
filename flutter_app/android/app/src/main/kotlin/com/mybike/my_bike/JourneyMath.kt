package com.mybike.my_bike

import kotlin.math.cos
import kotlin.math.sqrt

/** What is decided about a journey from its positions alone. No Android in here, so it can be tested. */
object JourneyMath {

    /** [t] in ms, [acc] in metres, [speed] in metres a second or -1. */
    data class P(val t: Long, val lat: Double, val lng: Double, val acc: Float, val speed: Float) {
        fun line() = "$t,$lat,$lng,$acc,$speed"
    }

    /** Standing still for so long ends a journey. It may only be a jam or a level crossing. */
    const val REST_MS = 12 * 60_000L

    /** The same once the phone has noticed that one got out. */
    const val REST_OUT_MS = 2 * 60_000L
    private const val MOVED_M = 60.0
    private const val LEAST_M = 400.0

    /** Slower than this all the way it was a walk. About 13 km/h. */
    private const val VEHICLE_MS = 3.6

    fun parse(line: String): P? {
        val f = line.split(",")
        if (f.size != 5) return null
        return P(
            f[0].toLongOrNull() ?: return null, f[1].toDoubleOrNull() ?: return null, f[2].toDoubleOrNull() ?: return null,
            f[3].toFloatOrNull() ?: return null, f[4].toFloatOrNull() ?: return null,
        )
    }

    fun metres(a: P, b: P): Double {
        val r = Math.PI / 180
        val x = (b.lng - a.lng) * r * cos((a.lat + b.lat) / 2 * r)
        val y = (b.lat - a.lat) * r
        return sqrt(x * x + y * y) * 6_371_000
    }

    /** Follows whether one still gets on. */
    class Rest {
        private var at: P? = null

        /** One got out, as far as the phone can tell. Taken back when it goes on. */
        var out = false

        fun add(p: P) {
            val a = at
            if (a == null || metres(a, p) > MOVED_M + p.acc) {
                at = p
                if (a != null) out = false
            }
        }

        fun over(now: Long): Boolean = at?.let { now - it.t > (if (out) REST_OUT_MS else REST_MS) } ?: false
    }

    /** The points of the way, without the wait at its end. Null when it was no journey in a vehicle. */
    fun journey(all: List<P>): List<P>? {
        val good = all.filter { it.acc <= 60f }.sortedBy { it.t }
        if (good.size < 5) return null
        var last = 0
        for (i in 1 until good.size) if (metres(good[last], good[i]) > MOVED_M + good[i].acc) last = i
        if (last == 0) return null
        val way = good.subList(0, last + 1)
        var sum = 0.0
        var from = way.first()
        val speeds = ArrayList<Double>()
        for (p in way.drop(1)) {
            val m = metres(from, p)
            // Small steps are the position trembling.
            if (m < 15) continue
            val sec = (p.t - from.t) / 1000.0
            // A jump of the position is no movement.
            if (sec > 0 && m / sec < 60) {
                sum += m
                speeds.add(m / sec)
            }
            from = p
        }
        if (sum < LEAST_M || speeds.isEmpty()) return null
        speeds.sort()
        return if (speeds[(speeds.size * 0.8).toInt().coerceAtMost(speeds.size - 1)] < VEHICLE_MS) null else way
    }

    fun distance(way: List<P>): Double {
        var sum = 0.0
        var from = way.first()
        for (p in way.drop(1)) {
            val m = metres(from, p)
            if (m < 15) continue
            val sec = (p.t - from.t) / 1000.0
            if (sec > 0 && m / sec < 60) sum += m
            from = p
        }
        return sum
    }
}
