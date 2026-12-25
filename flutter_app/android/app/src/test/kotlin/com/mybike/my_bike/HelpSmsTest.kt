package com.mybike.my_bike

import android.app.Activity
import android.telephony.SmsManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class HelpSmsTest {
    @Test
    fun withoutNetworkItWaitsAndTriesAgain() {
        for (code in listOf(SmsManager.RESULT_ERROR_NO_SERVICE, SmsManager.RESULT_ERROR_RADIO_OFF)) {
            for (tries in 1..HelpSms.WAITS.size) assertEquals(HelpSms.Next.AGAIN, HelpSms.after(code, tries))
            assertEquals(HelpSms.Next.OTHER, HelpSms.after(code, HelpSms.WAITS.size + 1))
        }
        // Android lets an app send about thirty parts in half an hour; one message can have three.
        val inHalfAnHour = HelpSms.WAITS.runningReduce { a, b -> a + b }.count { it <= 30 * 60_000L } + 1
        assertTrue("$inHalfAnHour", inHalfAnHour * 3 <= 24)
    }

    @Test
    fun aNumberThatDoesNotWorkDoesNotHoldUpTheOthers() {
        assertEquals(HelpSms.Next.DONE, HelpSms.after(Activity.RESULT_OK, 1))
        assertEquals(HelpSms.Next.AGAIN, HelpSms.after(SmsManager.RESULT_ERROR_GENERIC_FAILURE, 1))
        assertEquals(HelpSms.Next.OTHER, HelpSms.after(SmsManager.RESULT_ERROR_GENERIC_FAILURE, 2))
    }

    @Test
    fun theLinkIsTheSameInEveryLanguage() {
        val was = java.util.Locale.getDefault()
        java.util.Locale.setDefault(java.util.Locale.forLanguageTag("mr-IN-u-nu-deva"))
        try {
            assertEquals("Help\nhttps://maps.google.com/?q=18.520400,73.856700", HelpSms.text("Help", 18.5204, 73.8567))
        } finally {
            java.util.Locale.setDefault(was)
        }
        assertEquals("Help", HelpSms.text("Help", null, 73.8))
    }
}
