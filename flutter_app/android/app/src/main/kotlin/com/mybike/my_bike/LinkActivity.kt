package com.mybike.my_bike

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle

/**
 * Takes a link to a lent vehicle and hands it to My Bike. A step of its own, because Android
 * would otherwise open My Bike a second time inside the app the link was tapped in.
 */
class LinkActivity : Activity() {
    companion object {
        /** What the link said, until the app asks for it. */
        @Volatile
        var pending: Map<String, String?>? = null

        /** https://…/ride?l=mr#link, or mybike://ride/link?k=key&l=mr from that page. */
        fun read(scheme: String?, path: String?, fragment: String?, key: String?, lang: String?): Map<String, String?>? {
            val token = if (scheme == "mybike") path?.trim('/') else fragment
            if (!LentQueue.isToken(token)) return null
            return mapOf("token" to token, "key" to key.takeIf { scheme == "mybike" && LentQueue.isKey(it) }, "lang" to lang.takeIf { it in setOf("en", "hi", "mr", "ur") })
        }

        private fun read(u: Uri?) = u?.let { read(it.scheme, it.path, it.fragment, it.getQueryParameter("k"), it.getQueryParameter("l")) }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        read(intent?.data)?.let { pending = it }
        startActivity(Intent(this, MainActivity::class.java).apply {
            action = MainActivity.ACTION_LENT
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        })
        finish()
    }
}
