package com.mybike.my_bike

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class CrashMathTest {
    private class Ride(range: Double = 78.4) {
        val m = CrashMath(range)
        var t = 1_000L
        var crash = 0

        /** [sec] seconds at [kmh], the phone lying as [down] says, shaken by [shake]; [gps] false without positions. */
        fun go(sec: Int, kmh: Double, down: DoubleArray = UP, shake: Double = 0.0, gps: Boolean = true) = apply {
            repeat(sec) {
                if (gps) m.speed(t, kmh / 3.6)
                repeat(50) { i ->
                    val s = if (i % 2 == 0) shake else -shake
                    if (m.shake(t, down[0] * (9.81 + s), down[1] * (9.81 + s), down[2] * (9.81 + s))) crash++
                    t += 20
                }
            }
        }

        fun knock(g: Double) = apply { if (m.shake(t, 0.0, g * 9.81, 0.0)) crash++; t += 20 }
    }

    private companion object {
        val UP = doubleArrayOf(0.0, 1.0, 0.0)
        val SIDE = doubleArrayOf(1.0, 0.0, 0.0)
    }

    @Test
    fun aFallThatNobodyGetsUpFrom() {
        val r = Ride().go(20, 45.0, shake = 3.0).knock(6.0).go(2, 12.0, SIDE, 8.0).go(15, 0.0, SIDE, 0.1)
        assertEquals(0, r.crash)
        assertEquals(1, r.go(5, 0.0, SIDE, 0.1).crash)
        assertEquals("said once", 1, r.go(120, 0.0, SIDE, 0.1).crash)
    }

    @Test
    fun alsoWithoutPositionsAfterwardsAndWithASmallSensor() {
        assertEquals(1, Ride(39.2).go(20, 45.0).knock(4.0).go(25, 0.0, SIDE, 0.1, gps = false).crash)
        assertTrue(CrashMath.fits(39.2))
        assertFalse(CrashMath.fits(19.6))
    }

    @Test
    fun badRoadsAndRedLightsAreNoCrash() {
        assertEquals("a pothole on the way", 0, Ride().go(20, 45.0).knock(7.0).go(60, 40.0).crash)
        assertEquals("a pothole, then a red light", 0, Ride().go(20, 45.0).knock(6.0).go(5, 15.0).go(80, 0.0, shake = 0.3).crash)
        assertEquals("hard braking", 0, Ride().go(20, 60.0).go(2, 20.0, shake = 9.0).go(60, 0.0).crash)
        assertEquals("dropped while walking", 0, Ride().go(20, 5.0).knock(9.0).go(60, 0.0, SIDE).crash)
        assertEquals("dropped long after riding", 0, Ride().go(20, 50.0).go(10, 0.0).knock(9.0).go(60, 0.0, SIDE).crash)
        assertEquals("fell off, and the bike rode on", 0, Ride().go(20, 45.0).knock(6.0).go(12, 40.0, SIDE).go(60, 0.0, SIDE).crash)
    }

    @Test
    fun whoGetsUpAndMovesNeedsNoHelp() {
        assertEquals(0, Ride().go(20, 45.0).knock(6.0).go(3, 5.0, SIDE, 6.0).go(100, 0.0, SIDE, 3.0).crash)
    }

    @Test
    fun aVeryHardKnockCountsHoweverThePhoneLies() {
        assertEquals(1, Ride(156.8).go(20, 60.0).knock(10.0).go(25, 0.0, shake = 0.1).crash)
    }

    @Test
    fun theNextRideIsWatchedAgain() {
        val r = Ride().go(20, 45.0).knock(6.0).go(60, 40.0).knock(6.0).go(25, 0.0, SIDE, 0.1)
        assertEquals(1, r.crash)
    }
}
