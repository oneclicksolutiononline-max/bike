package com.mybike.my_bike

import android.content.Context
import android.content.SharedPreferences
import java.io.File
import org.json.JSONArray
import org.json.JSONObject

/**
 * Journeys on this phone that My Bike has not looked at yet, and the places where one stood or
 * walked before them. All of it is private to the app and is deleted once it was taken over.
 */
object JourneyLog {
    private const val PLACES = 8

    fun prefs(c: Context): SharedPreferences = c.getSharedPreferences("journeys", Context.MODE_PRIVATE)
    private fun dir(c: Context) = File(c.filesDir, "journeys").apply { mkdirs() }

    fun on(c: Context) = prefs(c).getBoolean("on", false)
    fun paused(c: Context) = prefs(c).getLong("paused_until", 0) > System.currentTimeMillis()
    fun word(c: Context, english: String): String = prefs(c).getString("w_$english", null) ?: english

    /** Where one was when the phone noticed walking or standing: a vehicle is only noticed later. */
    fun addPlace(c: Context, kind: String, p: JourneyMath.P) {
        val old = JSONArray(prefs(c).getString("places", "[]"))
        val all = JSONArray()
        for (i in maxOf(0, old.length() - PLACES + 1) until old.length()) all.put(old.get(i))
        all.put(JSONObject().put("kind", kind).put("t", p.t).put("lat", p.lat).put("lng", p.lng).put("acc", p.acc.toDouble()))
        prefs(c).edit().putString("places", all.toString()).apply()
    }

    fun open(c: Context, id: Long) = File(dir(c), "$id.csv")

    fun add(c: Context, id: Long, p: JourneyMath.P) {
        try {
            open(c, id).appendText(p.line() + "\n")
        } catch (_: Exception) {
        }
    }

    /** Closes a journey. Returns its way, or null when it was none and is forgotten. */
    fun close(c: Context, id: Long): List<JourneyMath.P>? {
        val file = open(c, id)
        val way = try {
            JourneyMath.journey(file.readLines().mapNotNull(JourneyMath::parse))
        } catch (_: Exception) {
            null
        }
        if (way != null) {
            val points = JSONArray()
            for (p in way) points.put(JSONArray().put(p.t).put(p.lat).put(p.lng).put(p.acc.toDouble()).put(p.speed.toDouble()))
            val done = File(dir(c), "$id.part")
            done.writeText(JSONObject().put("id", id).put("points", points).put("places", JSONArray(prefs(c).getString("places", "[]"))).toString())
            done.renameTo(File(dir(c), "$id.json"))
        }
        file.delete()
        return way
    }

    /** Everything finished, as text. What Android cut short is closed first. */
    fun finished(c: Context): List<String> {
        for (f in dir(c).listFiles { f -> f.name.endsWith(".csv") } ?: emptyArray()) {
            val id = f.name.removeSuffix(".csv").toLongOrNull()
            if (id == null) f.delete() else if (id != JourneyService.running) close(c, id)
        }
        return (dir(c).listFiles { f -> f.name.endsWith(".json") } ?: emptyArray()).sortedBy { it.name }.map { it.readText() }
    }

    fun taken(c: Context, id: Long) {
        File(dir(c), "$id.json").delete()
    }

    fun forget(c: Context) {
        dir(c).listFiles()?.forEach { it.delete() }
        prefs(c).edit().clear().apply()
    }
}
