package com.mybike.my_bike

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class FaultsTest {
    @Test
    fun `a stack keeps the start of every cause`() {
        val deep = { n: Int -> (1..n).joinToString("\n") { "\tat a.b.C.f$it(C.kt:$it)" } }
        val said = Faults.short("java.lang.IllegalStateException: x\n${deep(60)}\nCaused by: java.io.IOException: y\n${deep(60)}")
        val lines = said.lines()
        assertEquals(28, lines.size)
        assertEquals("at a.b.C.f1(C.kt:1)", lines[1])
        assertTrue(lines[14].startsWith("Caused by: java.io.IOException"))
    }

    @Test
    fun `of a hanging app only the main thread is told`() {
        val trace = """
            ----- pid 1 at 2026 -----
            "Signal Catcher" daemon prio=10
              at x.Other.run(Other.java:1)

            "main" prio=5 tid=1 Blocked
              | group="main" sCount=1
              native: #00 pc 0004 libc.so
              at com.mybike.my_bike.MainActivity.onCreate(MainActivity.kt:40)
              - waiting to lock <0x1> held by thread 9

            "Later" prio=5
              at y.Z.run(Z.java:1)
        """.trimIndent()
        assertEquals("native: #00 pc 0004 libc.so\nat com.mybike.my_bike.MainActivity.onCreate(MainActivity.kt:40)\n- waiting to lock <0x1> held by thread 9", Faults.mainThread(trace.lineSequence()))
        assertEquals("", Faults.mainThread(sequenceOf("nothing here")))
    }
}
