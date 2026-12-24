package com.mybike.my_bike

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import java.io.File

/**
 * The backups that are made by themselves, in Download/My Bike: they are still there when the app
 * has been removed. Needs no permission from Android 10 on; before that it is not offered.
 */
object BackupShelf {
    private const val FOLDER = "My Bike"
    const val START = "my-bike-auto-"
    private const val KEEP = 3

    val possible get() = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q

    fun put(context: Context, from: File, name: String): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !name.startsWith(START)) return false
        val resolver = context.contentResolver
        val place = "${Environment.DIRECTORY_DOWNLOADS}/$FOLDER"
        val shelf = MediaStore.Downloads.getContentUri(MediaStore.VOLUME_EXTERNAL_PRIMARY)
        val uri = resolver.insert(shelf, ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.MIME_TYPE, "application/octet-stream")
            put(MediaStore.Downloads.RELATIVE_PATH, place)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }) ?: return false
        try {
            val out = resolver.openOutputStream(uri) ?: throw java.io.IOException("No room")
            out.use { to -> from.inputStream().use { it.copyTo(to) } }
            // Until now nobody else could see it, so a half written one is never taken for a backup.
            resolver.update(uri, ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }, null, null)
        } catch (e: Exception) {
            resolver.delete(uri, null, null)
            throw e
        }
        // The new one is safe: older ones can go. Only what this app has made is found here.
        val old = mutableListOf<Long>()
        resolver.query(shelf, arrayOf(MediaStore.Downloads._ID), "${MediaStore.Downloads.RELATIVE_PATH} LIKE ? AND ${MediaStore.Downloads.DISPLAY_NAME} LIKE ?",
            arrayOf("$place%", "$START%"), "${MediaStore.Downloads.DATE_ADDED} DESC, ${MediaStore.Downloads._ID} DESC")?.use {
            while (it.moveToNext()) old += it.getLong(0)
        }
        for (id in old.drop(KEEP)) resolver.delete(android.content.ContentUris.withAppendedId(shelf, id), null, null)
        return true
    }
}
