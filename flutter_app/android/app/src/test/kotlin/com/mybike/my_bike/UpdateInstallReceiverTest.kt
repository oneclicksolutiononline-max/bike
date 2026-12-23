package com.mybike.my_bike

import android.content.pm.PackageInstaller
import org.junit.Assert.assertEquals
import org.junit.Test

class UpdateInstallReceiverTest {
    private fun says(word: String, status: Int, message: String = "") =
        assertEquals(message, word, UpdateInstallReceiver.wordFor(status, message))

    @Test
    fun aNoOfThePersonIsNotARefusalByPlayProtect() {
        val aborted = PackageInstaller.STATUS_FAILURE_ABORTED
        says("cancelled", aborted, "INSTALL_FAILED_ABORTED: User rejected permissions")
        says("cancelled", aborted)
        says("protect", aborted, "INSTALL_FAILED_VERIFICATION_FAILURE: Install not allowed")
        says("timeout", aborted, "INSTALL_FAILED_VERIFICATION_TIMEOUT")
    }

    @Test
    fun everythingElseHasItsOwnWord() {
        says("blocked", PackageInstaller.STATUS_FAILURE_BLOCKED)
        says("blocked", PackageInstaller.STATUS_FAILURE_INCOMPATIBLE, "INSTALL_FAILED_USER_RESTRICTED: Install canceled by user")
        says("conflict", PackageInstaller.STATUS_FAILURE_CONFLICT, "INSTALL_FAILED_UPDATE_INCOMPATIBLE: signatures do not match")
        says("incompatible", PackageInstaller.STATUS_FAILURE_INCOMPATIBLE, "INSTALL_FAILED_NO_MATCHING_ABIS")
        says("invalid", PackageInstaller.STATUS_FAILURE_INVALID, "INSTALL_PARSE_FAILED_NOT_APK")
        says("storage", PackageInstaller.STATUS_FAILURE_STORAGE)
        says("failed", PackageInstaller.STATUS_FAILURE)
        says("success", PackageInstaller.STATUS_SUCCESS)
        says("pending_user_action", PackageInstaller.STATUS_PENDING_USER_ACTION)
    }
}
