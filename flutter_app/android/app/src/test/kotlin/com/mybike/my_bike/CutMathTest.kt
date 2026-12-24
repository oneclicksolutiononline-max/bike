package com.mybike.my_bike

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertNull
import org.junit.Test

class CutMathTest {
    private fun box(l: Int, t: Int, r: Int, b: Int) = { x: Int, y: Int -> if (x in l..r && y in t..b) 255 else 0 }

    @Test
    fun `only what is seen stays`() = assertArrayEquals(intArrayOf(10, 30, 89, 79), CutMath.seen(box(10, 30, 89, 79), 100, 100))

    @Test
    fun `a speck or an empty picture is no vehicle`() {
        assertNull(CutMath.seen(box(4, 4, 9, 9), 100, 100))
        assertNull(CutMath.seen({ _, _ -> 0 }, 100, 100))
        assertNull(CutMath.seen({ _, _ -> 20 }, 100, 100))
    }
}
