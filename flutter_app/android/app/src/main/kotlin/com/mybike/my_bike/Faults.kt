package com.mybike.my_bike

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import org.json.JSONObject
import java.io.File

/**
 * Remembers why My Bike stopped, until it is open again and can say so. The app takes out
 * whatever could name someone before anything is sent.
 */
object Faults {
    private const val FILE = "faults.txt"
    private const val MOST_BYTES = 60_000L

    fun listen(context: Context) {
        val before = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            try {
                note(context, error)
            } catch (_: Throwable) {
                // It is ending anyway; nothing may stand in the way of that.
            }
            before?.uncaughtException(thread, error)
        }
    }

    private fun note(context: Context, error: Throwable) {
        val file = File(context.filesDir, FILE)
        if (file.length() > MOST_BYTES) return
        val said = JSONObject()
            .put("kind", "android")
            .put("error", "${error.javaClass.name}: ${error.message ?: ""}".take(400))
            .put("stack", short(error.stackTraceToString()))
        file.appendText(said.toString() + "\n")
    }

    /** The first lines of each cause; the rest is the same in every fault. */
    fun short(stack: String): String {
        val out = StringBuilder()
        var lines = 0
        for (line in stack.lineSequence()) {
            if (line.startsWith("Caused by")) lines = 0
            if (lines++ < 14 && out.length < 4500) out.append(line.trim()).append('\n')
        }
        return out.toString().trim()
    }

    /** What the main thread was doing, out of the long report that Android writes when an app hangs. */
    fun mainThread(trace: Sequence<String>): String {
        val out = StringBuilder()
        var inside = false
        for (line in trace) {
            if (line.startsWith("\"main\"")) inside = true
            else if (inside && line.isBlank()) break
            val said = line.trim()
            if (inside && (said.startsWith("at ") || said.startsWith("native:") || said.startsWith("- wait")) && out.length < 4500) out.append(said).append('\n')
        }
        return out.toString().trim()
    }

    /** Everything since the last time, and forgets it. */
    fun take(context: Context): List<Map<String, Any?>> {
        val out = mutableListOf<Map<String, Any?>>()
        val file = File(context.filesDir, FILE)
        if (file.exists()) {
            for (line in file.readLines()) {
                val j = try { JSONObject(line) } catch (_: Exception) { continue }
                out += mapOf("kind" to j.optString("kind"), "error" to j.optString("error"), "stack" to j.optString("stack"))
            }
            file.delete()
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) out += endings(context)
        return out.takeLast(10)
    }

    private fun endings(context: Context): List<Map<String, Any?>> {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return emptyList()
        val prefs = context.getSharedPreferences("faults", Context.MODE_PRIVATE)
        val known = prefs.getLong("until", -1)
        val manager = context.getSystemService(ActivityManager::class.java) ?: return emptyList()
        val all = try { manager.getHistoricalProcessExitReasons(null, 0, 10) } catch (_: Exception) { return emptyList() }
        prefs.edit().putLong("until", all.maxOfOrNull { it.timestamp } ?: maxOf(known, 0)).apply()
        // What happened before this was there is not looked at.
        if (known < 0) return emptyList()
        return all.filter { it.timestamp > known }.mapNotNull { e ->
            val kind = when (e.reason) {
                ApplicationExitInfo.REASON_ANR -> "stuck"
                ApplicationExitInfo.REASON_CRASH_NATIVE -> "native"
                else -> return@mapNotNull null
            }
            // Only the report of a hanging app is text that can be read.
            val stack = if (kind != "stuck") "" else try {
                e.traceInputStream?.bufferedReader()?.useLines { mainThread(it) } ?: ""
            } catch (_: Exception) { "" }
            mapOf("kind" to kind, "error" to (e.description ?: if (kind == "stuck") "Not answering" else "Native crash").take(400), "stack" to stack)
        }
    }
}
