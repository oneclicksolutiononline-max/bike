package com.mybike.my_bike

import java.io.File
import java.io.IOException
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertThrows
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

/** The files were made by scripts/make_patches.py, so both sides are held to the same shape. */
class PatchFileTest {
    @get:Rule
    val folder = TemporaryFolder()
    private lateinit var out: File
    private fun given(name: String) = File(javaClass.getResource("/patch/$name")!!.toURI())

    @Before
    fun place() {
        out = File(folder.root, "out.zip")
    }

    @Test
    fun theVeryFileOfTheReleaseComesOut() {
        val sha = PatchFile.apply(given("old.zip"), given("one.patch"), out)
        assertArrayEquals(given("new.zip").readBytes(), out.readBytes())
        assertEquals(PatchFile.sha256(given("new.zip")), sha)
    }

    @Test
    fun anotherOldFileIsRefusedAndNothingStays() {
        assertThrows(IOException::class.java) { PatchFile.apply(given("new.zip"), given("one.patch"), out) }
        assertFalse(out.exists())
    }

    @Test
    fun aDamagedPatchNeverGivesAFile() {
        val good = given("one.patch").readBytes()
        val bad = folder.newFile()
        for (at in listOf(0, 9, 60, good.size / 2, good.size - 3)) {
            bad.writeBytes(good.clone().also { it[at] = (it[at] + 1).toByte() })
            assertThrows("byte $at", Exception::class.java) { PatchFile.apply(given("old.zip"), bad, out) }
            assertFalse("byte $at", out.exists())
        }
        bad.writeBytes(good.copyOf(good.size - 200))
        assertThrows(Exception::class.java) { PatchFile.apply(given("old.zip"), bad, out) }
        assertFalse(out.exists())
    }
}
