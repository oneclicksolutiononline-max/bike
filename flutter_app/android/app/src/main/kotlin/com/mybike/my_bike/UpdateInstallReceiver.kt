package com.mybike.my_bike

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInstaller
import android.os.Build

/**
 * Hears from Android how an installation goes and says it in one word. Android puts
 * several different things under STATUS_FAILURE_ABORTED: the person said no, but also that
 * Play Protect refused the file or did not answer in time.
 */
class UpdateInstallReceiver : BroadcastReceiver() {

    companion object {
        const val EXTRA_QUIET = "quiet"
        var statusCallback: ((Map<String, Any?>) -> Unit)? = null

        fun wordFor(status: Int, message: String): String {
            val m = message.uppercase()
            return when {
                status == PackageInstaller.STATUS_PENDING_USER_ACTION -> "pending_user_action"
                status == PackageInstaller.STATUS_SUCCESS -> "success"
                m.contains("VERIFICATION_TIMEOUT") -> "timeout"
                m.contains("VERIFICATION_FAILURE") -> "protect"
                m.contains("USER_RESTRICTED") || status == PackageInstaller.STATUS_FAILURE_BLOCKED -> "blocked"
                m.contains("INSUFFICIENT_STORAGE") || status == PackageInstaller.STATUS_FAILURE_STORAGE -> "storage"
                m.contains("UPDATE_INCOMPATIBLE") || m.contains("VERSION_DOWNGRADE") ||
                    status == PackageInstaller.STATUS_FAILURE_CONFLICT -> "conflict"
                status == PackageInstaller.STATUS_FAILURE_INCOMPATIBLE -> "incompatible"
                status == PackageInstaller.STATUS_FAILURE_INVALID -> "invalid"
                status == PackageInstaller.STATUS_FAILURE_ABORTED -> "cancelled"
                // STATUS_FAILURE_TIMEOUT, from Android 14 on.
                status == 8 -> "timeout"
                else -> "failed"
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
        val message = intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE) ?: ""
        val word = wordFor(status, message)
        if (word == "pending_user_action") {
            // Android lets nothing open while the person is somewhere else. The question is
            // then asked when they come back and press Install.
            if (intent.getBooleanExtra(EXTRA_QUIET, false)) {
                val id = intent.getIntExtra(PackageInstaller.EXTRA_SESSION_ID, -1)
                try { context.packageManager.packageInstaller.abandonSession(id) } catch (_: Exception) {}
                statusCallback?.invoke(mapOf("status" to "ask_later"))
                return
            }
            val confirm = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                intent.getParcelableExtra(Intent.EXTRA_INTENT, Intent::class.java)
            } else {
                @Suppress("DEPRECATION")
                intent.getParcelableExtra(Intent.EXTRA_INTENT)
            }
            if (confirm != null) context.startActivity(confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        }
        statusCallback?.invoke(mapOf("status" to word, "code" to status))
    }
}
