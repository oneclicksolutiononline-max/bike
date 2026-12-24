package com.mybike.my_bike

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class LentQueueTest {
    private val token = "Ab3_-Ab3_-Ab3_-Ab3_-Ab"
    private val key = "0123456789abcdef0123456789abcdef"
    private fun fix(at: Long, speed: Double? = 8.0) = LentQueue.Fix(at, 18.52, 73.85, speed, 6.0)

    @Test
    fun nothingIsLostBetweenSendingAndTheAnswer() {
        val q = LentQueue()
        for (i in 0 until 1000) assertTrue(q.add(fix(i * 2000L)))
        assertFalse("too soon", q.add(fix(999 * 2000L + 500)))
        val part = q.batch()
        assertEquals(400, part.size)
        // New ones arrive while the first are on their way.
        q.add(fix(3_000_000))
        q.sent(part.size)
        assertEquals(601, q.size)
        assertEquals(800_000L, q.batch().first().at)
    }

    @Test
    fun itIsTheSameAfterTheAppWasStopped() {
        val q = LentQueue()
        q.add(fix(1000))
        q.add(fix(4000, null))
        // Stopped in the middle of writing a line.
        val again = LentQueue.read(q.text() + "7000,18.5")
        assertEquals(q.batch(), again.batch())
        assertEquals(0, LentQueue.read("").size)
    }

    @Test
    fun aLongTimeWithoutInternetKeepsTheWholeWay() {
        val q = LentQueue(most = 100)
        for (i in 0..100) q.add(fix(i * 2000L))
        assertEquals(51, q.size)
        assertEquals(listOf(0L, 200_000L), q.batch().map { it.at }.let { listOf(it.first(), it.last()) })
    }

    @Test
    fun whatIsSentIsWhatTheServerReads() {
        assertEquals(
            """{"key":"$key","now":5000,"app":true,"signal":"off","fixes":[[1000,18.520000,73.850000,8.00,6.0],[4000,18.520000,73.850000,null,6.0]]}""",
            LentQueue.body(key, 5000, "off", listOf(fix(1000), fix(4000, null))),
        )
    }

    @Test
    fun onlyRealLinksAreTaken() {
        assertEquals(mapOf("token" to token, "key" to null, "lang" to "mr"), LinkActivity.read("https", "/ride", token, key, "mr"))
        assertEquals(mapOf("token" to token, "key" to key, "lang" to null), LinkActivity.read("mybike", "/$token", null, key, "xx"))
        assertNull(LinkActivity.read("https", "/ride", "short", null, null))
        assertNull(LinkActivity.read("mybike", "/../$token", null, key, null))
        assertEquals(null, LinkActivity.read("mybike", "/$token", null, "\"},{", null)!!["key"])
    }
}
