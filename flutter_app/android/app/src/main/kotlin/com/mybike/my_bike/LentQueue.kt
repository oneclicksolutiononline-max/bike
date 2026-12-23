package com.mybike.my_bike

import java.util.Locale

/**
 * Positions on a lent vehicle that the owner has not got yet, oldest first. They are written to
 * a file line by line, so nothing is lost without internet or when Android stops the app.
 */
class LentQueue(private val most: Int = 40000) {
    /** [at] is by the phone's own clock; the server works out how long ago that was. */
    data class Fix(val at: Long, val lat: Double, val lng: Double, val speed: Double?, val accuracy: Double) {
        fun line() = "$at,$lat,$lng,${speed ?: ""},$accuracy"
        fun json() = String.format(Locale.US, "[%d,%.6f,%.6f,%s,%.1f]", at, lat, lng, speed?.let { String.format(Locale.US, "%.2f", it) } ?: "null", accuracy)
    }

    companion object {
        /** Two a second tell nothing more than one every two seconds. */
        const val APART_MS = 1800L
        const val BATCH = 400
        private val TOKEN = Regex("[A-Za-z0-9_-]{22}")
        private val KEY = Regex("[A-Za-z0-9-]{16,64}")

        fun isToken(s: String?) = s != null && TOKEN.matches(s)
        fun isKey(s: String?) = s != null && KEY.matches(s)

        fun read(text: String): LentQueue {
            val q = LentQueue()
            for (line in text.lineSequence()) {
                val f = line.split(",")
                if (f.size != 5) continue
                q.list.add(Fix(f[0].toLongOrNull() ?: continue, f[1].toDoubleOrNull() ?: continue, f[2].toDoubleOrNull() ?: continue, f[3].toDoubleOrNull(), f[4].toDoubleOrNull() ?: continue))
            }
            return q
        }

        /** What is sent. Every value is a number or one of our own words, so nothing has to be escaped. */
        fun body(key: String, now: Long, signal: String, fixes: List<Fix>) =
            """{"key":"$key","now":$now,"app":true,"signal":"$signal","fixes":[${fixes.joinToString(",") { it.json() }}]}"""
    }

    private val list = ArrayList<Fix>()
    val size get() = list.size

    /** False when it came too soon after the one before. */
    fun add(f: Fix): Boolean {
        val last = list.lastOrNull()
        if (last != null && f.at - last.at < APART_MS) return false
        list.add(f)
        // More than a day without internet: every other one is enough.
        if (list.size > most) {
            val half = list.filterIndexed { i, _ -> i % 2 == 0 }
            list.clear()
            list.addAll(half)
        }
        return true
    }

    fun batch(): List<Fix> = list.take(BATCH)
    fun sent(n: Int) { list.subList(0, minOf(n, list.size)).clear() }
    fun text(): String = list.joinToString("") { it.line() + "\n" }
}
