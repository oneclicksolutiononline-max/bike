package com.mybike.my_bike

import java.io.BufferedInputStream
import java.io.BufferedOutputStream
import java.io.DataInputStream
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.io.InputStream
import java.io.RandomAccessFile
import java.security.DigestOutputStream
import java.security.MessageDigest
import java.util.zip.InflaterInputStream

/**
 * Turns the APK that is on the phone into the new one with the little that changed. The other side
 * of it, and the shape of the file, is in scripts/make_patches.py. No Android in here.
 */
object PatchFile {
    private const val COPY = 0
    private const val ADD = 1
    private const val RAW = 2
    private const val PART = 64 * 1024

    /** No more than the file says; so three streams can stand behind each other in one file. */
    private class Limited(private val from: InputStream, private var left: Long) : InputStream() {
        override fun read(): Int = if (left <= 0) -1 else from.read().also { if (it >= 0) left-- }
        override fun read(b: ByteArray, off: Int, len: Int): Int {
            if (left <= 0) return -1
            val n = from.read(b, off, minOf(len.toLong(), left).toInt())
            if (n > 0) left -= n
            return n
        }
        override fun close() = from.close()
    }

    private fun number(s: InputStream): Long {
        var v = 0L
        var shift = 0
        while (true) {
            val b = s.read()
            if (b < 0 || shift > 56) throw IOException("The patch ends too early")
            v = v or ((b and 0x7F).toLong() shl shift)
            if (b and 0x80 == 0) return v
            shift += 7
        }
    }

    private fun field(head: String, name: String): String =
        Regex("\"$name\":\"?([0-9a-f]+)").find(head)?.groupValues?.get(1) ?: throw IOException("The patch has no $name")

    fun sha256(file: File): String {
        val d = MessageDigest.getInstance("SHA-256")
        FileInputStream(file).use { s ->
            val b = ByteArray(PART)
            while (true) {
                val n = s.read(b)
                if (n < 0) break
                d.update(b, 0, n)
            }
        }
        return hex(d.digest())
    }

    private fun hex(b: ByteArray) = b.joinToString("") { "%02x".format(it) }

    /**
     * Writes the new file to [out] and returns its SHA-256. Throws when [old] is not the file the
     * patch was made for, or when the result is not exactly the one it promises; nothing stays then.
     */
    fun apply(old: File, patch: File, out: File): String {
        var done = false
        try {
            val head: String
            val begin: Long
            DataInputStream(FileInputStream(patch)).use { s ->
                val magic = ByteArray(8).also { s.readFully(it) }
                if (!magic.contentEquals("MBPATCH1".toByteArray())) throw IOException("Not a patch")
                val n = s.readInt()
                if (n !in 1..4096) throw IOException("Not a patch")
                head = String(ByteArray(n).also { s.readFully(it) }, Charsets.UTF_8)
                begin = 12L + n
            }
            val size = field(head, "size").toLong()
            if (old.length() != field(head, "base_size").toLong() || sha256(old) != field(head, "base")) throw IOException("Made for another version")
            val (opsN, diffN, rawN) = listOf("ops", "diff", "raw").map { field(head, it).toLong() }
            fun part(at: Long, n: Long): InputStream {
                val s = FileInputStream(patch)
                s.channel.position(at)
                return BufferedInputStream(InflaterInputStream(Limited(BufferedInputStream(s, PART), n)), PART)
            }
            val digest = MessageDigest.getInstance("SHA-256")
            var written = 0L
            RandomAccessFile(old, "r").use { from ->
                part(begin, opsN).use { ops -> part(begin + opsN, diffN).use { diff -> part(begin + opsN + diffN, rawN).use { raw ->
                    DigestOutputStream(BufferedOutputStream(out.outputStream(), PART), digest).use { to ->
                        val a = ByteArray(PART)
                        val b = ByteArray(PART)
                        fun fill(s: InputStream, into: ByteArray, n: Int) {
                            var k = 0
                            while (k < n) {
                                val r = s.read(into, k, n - k)
                                if (r < 0) throw IOException("The patch ends too early")
                                k += r
                            }
                        }
                        while (written < size) {
                            val kind = number(ops).toInt()
                            var left = number(ops)
                            if (left <= 0 || left > size - written) throw IOException("The patch does not fit")
                            written += left
                            if (kind == COPY || kind == ADD) from.seek(number(ops)) else if (kind != RAW) throw IOException("The patch does not fit")
                            while (left > 0) {
                                val n = minOf(left, PART.toLong()).toInt()
                                if (kind == RAW) fill(raw, a, n) else from.readFully(a, 0, n)
                                if (kind == ADD) {
                                    fill(diff, b, n)
                                    for (i in 0 until n) a[i] = (a[i] + b[i]).toByte()
                                }
                                to.write(a, 0, n)
                                left -= n
                            }
                        }
                    }
                } } }
            }
            val sha = hex(digest.digest())
            if (sha != field(head, "target")) throw IOException("The new file is not right")
            done = true
            return sha
        } finally {
            if (!done) out.delete()
        }
    }
}
