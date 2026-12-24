package com.mybike.my_bike

import com.mybike.my_bike.JourneyMath.P
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotNull
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class JourneyMathTest {
    /** North from one place at [ms] metres a second, a point every 4 seconds. */
    private fun drive(sec: Int, ms: Double, from: P = P(0, 18.5, 73.8, 8f, -1f)) =
        (0..sec step 4).map { from.copy(t = from.t + it * 1000L, lat = from.lat + it * ms / 111_195.0) }

    @Test
    fun aDriveIsAJourneyWithoutTheWaitAtItsEnd() {
        val way = drive(600, 9.0)
        val wait = (1..100).map { way.last().copy(t = way.last().t + it * 4000L) }
        val got = JourneyMath.journey(way + wait)!!
        assertEquals(5400.0, JourneyMath.distance(got), 120.0)
        assertTrue(got.last().t <= way.last().t)
    }

    @Test
    fun aWalkOrStandingIsNone() {
        assertNull(JourneyMath.journey(drive(1200, 1.4)))
        assertNull(JourneyMath.journey((0..200).map { P(it * 4000L, 18.5 + (it % 3) * 0.0001, 73.8, 12f, 0f) }))
        assertNull(JourneyMath.journey(emptyList()))
        assertNull("too short", JourneyMath.journey(drive(30, 9.0)))
    }

    @Test
    fun aJumpOfThePositionIsNotDriven() {
        val way = drive(600, 9.0).toMutableList()
        way.add(80, way[80].copy(t = way[80].t + 1, lat = way[80].lat + 0.2))
        assertEquals(5400.0, JourneyMath.distance(JourneyMath.journey(way)!!), 250.0)
    }

    @Test
    fun aJamDoesNotEndItButGettingOutDoes() {
        val rest = JourneyMath.Rest()
        val p = P(0, 18.5, 73.8, 8f, -1f)
        rest.add(p)
        assertFalse(rest.over(JourneyMath.REST_MS - 1))
        assertTrue(rest.over(JourneyMath.REST_MS + 1))
        rest.out = true
        assertTrue(rest.over(JourneyMath.REST_OUT_MS + 1))
        // It went on: the phone was wrong about getting out.
        rest.add(p.copy(t = 200_000, lat = 18.503))
        assertFalse(rest.out)
        assertFalse(rest.over(200_000 + JourneyMath.REST_OUT_MS + 1))
    }

    @Test
    fun aLineComesBackAsItWas() {
        val p = P(1_766_000_000_000, 18.512345, 73.812345, 7.5f, 3.25f)
        assertEquals(p, JourneyMath.parse(p.line()))
        assertNull(JourneyMath.parse("1,2,3"))
        assertNotNull(JourneyMath.parse("1,2,3,4,5"))
    }
}
