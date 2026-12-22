package com.mybike.my_bike

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build

/**
 * Handles PackageInstaller session statuses and forwards visible user confirmation
 * intents cleanly without silent installs or forced uninstalls.
 */
class UpdateInstallReceiver : BroadcastReceiver() {

    companion object {
        var statusCallback: ((Map<String, Any?>) -> Unit)? = null
    }

    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: ""

        when (status) {
            PackageInstaller.STATUS_PENDING_USER_ACTION -> {
                val confirmIntent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                    intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
                } else {
                    @Suppress("DEPRECATION")
                    intent.getParcelableExtra(Intent.EXTRA_INTENT)
                }
                if (confirmIntent != null) {
                    confirmIntent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                    context.startActivity(confirmIntent)
                }
                statusCallback?.invoke(mapOf("status" to "pending_user_action", "message" to message))
            }
            PackageInstaller.STATUS_SUCCESS -> {
                statusCallback?.invoke(mapOf("status" to "success", "message" to message))
            }
            PackageInstaller.STATUS_FAILURE_ABORTED -> {
                statusCallback?.invoke(mapOf("status" to "cancelled", "message" to message))
            }
            PackageInstaller.STATUS_FAILURE_STORAGE -> {
                statusCallback?.invoke(mapOf("status" to "storage_error", "message" to message))
            }
            else -> {
                statusCallback?.invoke(mapOf("status" to "failed", "code" to status, "message" to message))
            }
        }
    }
}
