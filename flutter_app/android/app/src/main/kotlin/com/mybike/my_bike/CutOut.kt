package com.mybike.my_bike

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.google.android.gms.common.moduleinstall.InstallStatusListener
import com.google.android.gms.common.moduleinstall.ModuleInstall
import com.google.android.gms.common.moduleinstall.ModuleInstallRequest
import com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate.InstallState
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.segmentation.subject.SubjectSegmentation
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenter
import com.google.mlkit.vision.segmentation.subject.SubjectSegmenterOptions
import java.io.File
import java.util.concurrent.Executors

/** Where something is left in a picture whose background is gone. */
object CutMath {
    /** Left, top, right and bottom (both ends inside) of what is seen, or null when it is too little to be a vehicle. */
    fun seen(alpha: (Int, Int) -> Int, width: Int, height: Int): IntArray? {
        var left = width
        var top = height
        var right = -1
        var bottom = -1
        var count = 0L
        for (y in 0 until height) for (x in 0 until width) {
            if (alpha(x, y) < 48) continue
            count++
            if (x < left) left = x
            if (x > right) right = x
            if (y < top) top = y
            if (y > bottom) bottom = y
        }
        val enough = count >= width.toLong() * height / 20 && right - left >= width / 4 && bottom - top >= height / 8
        return if (enough) intArrayOf(left, top, right, bottom) else null
    }
}

/**
 * Takes the background off the photo of a vehicle. It happens on the phone: the photo goes nowhere. Google Play
 * services bring what does it, once, with the internet.
 */
object CutOut {
    private const val LARGEST = 1280
    private const val WAIT_MS = 90_000L

    fun make(activity: Activity, from: String, to: String, done: (Map<String, Any>) -> Unit) {
        val main = Handler(Looper.getMainLooper())
        var open = true
        var segmenter: SubjectSegmenter? = null
        fun end(answer: Map<String, Any>) = main.post {
            if (!open) return@post
            open = false
            segmenter?.close()
            done(answer)
        }
        try {
            val client = SubjectSegmentation.getClient(SubjectSegmenterOptions.Builder().enableForegroundBitmap().build())
            segmenter = client
            val installer = ModuleInstall.getClient(activity)
            var begun = false
            val listener = object : InstallStatusListener {
                override fun onInstallStatusUpdated(update: com.google.android.gms.common.moduleinstall.ModuleInstallStatusUpdate) {
                    when (update.installState) {
                        InstallState.STATE_COMPLETED -> {
                            installer.unregisterListener(this)
                            if (!begun) { begun = true; cut(client, from, to, ::end) }
                        }
                        InstallState.STATE_FAILED, InstallState.STATE_CANCELED -> {
                            installer.unregisterListener(this)
                            end(mapOf("ok" to false, "why" to "module"))
                        }
                    }
                }
            }
            installer.installModules(ModuleInstallRequest.newBuilder().addApi(client).setListener(listener).build())
                .addOnSuccessListener { if (it.areModulesAlreadyInstalled() && !begun) { begun = true; cut(client, from, to, ::end) } }
                .addOnFailureListener { end(mapOf("ok" to false, "why" to "module")) }
            main.postDelayed({ end(mapOf("ok" to false, "why" to "module")) }, WAIT_MS)
        } catch (_: Exception) {
            end(mapOf("ok" to false, "why" to "error"))
        }
    }

    private val work = Executors.newSingleThreadExecutor()

    private fun cut(client: SubjectSegmenter, from: String, to: String, end: (Map<String, Any>) -> Unit) = work.execute {
        val photo = read(from)
        if (photo == null) {
            end(mapOf("ok" to false, "why" to "error"))
        } else {
            client.process(InputImage.fromBitmap(photo, 0))
                .addOnSuccessListener(work) { end(try { keep(it.foregroundBitmap, to) } catch (_: Throwable) { mapOf("ok" to false, "why" to "error") }) }
                .addOnFailureListener { end(mapOf("ok" to false, "why" to "error")) }
        }
    }

    private fun read(path: String): Bitmap? {
        val size = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, size)
        var part = 1
        while (maxOf(size.outWidth, size.outHeight) / (part * 2) >= LARGEST) part *= 2
        return BitmapFactory.decodeFile(path, BitmapFactory.Options().apply { inSampleSize = part })
    }

    private fun keep(cut: Bitmap?, to: String): Map<String, Any> {
        val nothing = mapOf("ok" to false, "why" to "none")
        if (cut == null) return nothing
        val w = cut.width
        val pixels = IntArray(w * cut.height).also { cut.getPixels(it, 0, w, 0, 0, w, cut.height) }
        val (left, top, right, bottom) = CutMath.seen({ x, y -> pixels[y * w + x] ushr 24 }, w, cut.height) ?: return nothing
        val only = Bitmap.createBitmap(cut, left, top, right - left + 1, bottom - top + 1)
        @Suppress("DEPRECATION")
        val kind = if (Build.VERSION.SDK_INT >= 30) Bitmap.CompressFormat.WEBP_LOSSY else Bitmap.CompressFormat.WEBP
        File(to).apply { parentFile?.mkdirs() }.outputStream().use { only.compress(kind, 92, it) }
        return mapOf("ok" to true, "width" to only.width, "height" to only.height)
    }
}
