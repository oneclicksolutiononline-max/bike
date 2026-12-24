package com.mybike.my_bike

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageInfo
import android.content.pm.PackageInstaller
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import java.io.File
import java.io.FileInputStream
import java.security.MessageDigest

/**
 * Verifies a downloaded APK against the *currently installed* app identity and
 * signing certificate before opening Android's PackageInstaller with visible user confirmation.
 */
object AppUpdaterBridge {

    fun getInstalledInfo(context: Context): Map<String, Any?> {
        val pm = context.packageManager
        val pkgName = context.packageName
        val info = getPackageInfoWithCerts(pm, pkgName)
        val versionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            info.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            info.versionCode.toLong()
        }
        val certSha = extractCertSha256List(info)
        return mapOf(
            "packageName" to pkgName,
            "versionName" to (info.versionName ?: "0.0.0"),
            "versionCode" to versionCode,
            "signerSha256List" to certSha,
            "supportedAbis" to Build.SUPPORTED_ABIS.toList(),
            "sdkInt" to Build.VERSION.SDK_INT,
            "canRequestPackageInstalls" to canRequestInstalls(context),
        )
    }

    fun canRequestInstalls(context: Context): Boolean {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            context.packageManager.canRequestPackageInstalls()
        } else {
            true
        }
    }

    fun openUnknownSourcesSettings(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val intent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:${context.packageName}"),
            ).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            context.startActivity(intent)
        }
    }

    fun verifyApkFile(
        context: Context,
        apkPath: String,
        expectedAppId: String,
        expectedVersionCode: Long,
        expectedSignerSha256: String?,
    ): Map<String, Any?> {
        val file = File(apkPath)
        if (!file.exists() || !file.isFile || file.length() <= 0L) {
            return mapOf("valid" to false, "reason" to "APK file missing or empty")
        }

        val pm = context.packageManager
        val installed = getPackageInfoWithCerts(pm, context.packageName)
        val installedVersionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            installed.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            installed.versionCode.toLong()
        }
        val installedCerts = extractCertSha256List(installed).map { it.lowercase() }.toSet()

        val archiveInfo = getArchiveInfoWithCerts(pm, apkPath)
            ?: return mapOf("valid" to false, "reason" to "Downloaded file is not a valid Android APK")

        val archivePkg = archiveInfo.packageName ?: ""
        val archiveVersionCode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            archiveInfo.longVersionCode
        } else {
            @Suppress("DEPRECATION")
            archiveInfo.versionCode.toLong()
        }
        val archiveVersionName = archiveInfo.versionName ?: ""
        val archiveCerts = extractCertSha256List(archiveInfo).map { it.lowercase() }.toSet()

        if (archivePkg != context.packageName || archivePkg != expectedAppId) {
            return mapOf("valid" to false, "reason" to "Package ID mismatch ($archivePkg)")
        }
        if (archiveVersionCode <= installedVersionCode) {
            return mapOf("valid" to false, "reason" to "Downgrade or same build rejected ($archiveVersionCode <= $installedVersionCode)")
        }
        if (expectedVersionCode > 0 && archiveVersionCode != expectedVersionCode) {
            return mapOf("valid" to false, "reason" to "Manifest versionCode mismatch ($archiveVersionCode != $expectedVersionCode)")
        }
        if (archiveCerts.isEmpty()) {
            return mapOf("valid" to false, "reason" to "APK has no readable signing certificate")
        }
        // Anchor trust to the *currently installed* app's signing identity (not the downloaded feed!).
        if (installedCerts.isNotEmpty() && installedCerts.intersect(archiveCerts).isEmpty()) {
            return mapOf("valid" to false, "reason" to "Signing certificate does not match the installed app")
        }
        if (!expectedSignerSha256.isNullOrBlank() && !archiveCerts.contains(expectedSignerSha256.lowercase())) {
            return mapOf("valid" to false, "reason" to "Signing certificate does not match release metadata")
        }

        val minSdk = archiveInfo.applicationInfo?.minSdkVersion ?: 1
        if (Build.VERSION.SDK_INT < minSdk) {
            return mapOf("valid" to false, "reason" to "Android version too old (requires API $minSdk)")
        }

        return mapOf(
            "valid" to true,
            "packageName" to archivePkg,
            "versionName" to archiveVersionName,
            "versionCode" to archiveVersionCode,
            "signerSha256" to archiveCerts.firstOrNull(),
            "sizeBytes" to file.length(),
        )
    }

    /** A copy of this app's own file under a name that people recognise, to hand on. */
    fun ownFile(context: Context): Map<String, Any?> {
        val info = context.packageManager.getPackageInfo(context.packageName, 0)
        val folder = File(context.cacheDir, "handed_on").apply { mkdirs() }
        folder.listFiles()?.forEach { it.delete() }
        val copy = File(folder, "MyBike-${info.versionName}.apk")
        File(context.applicationInfo.sourceDir).copyTo(copy, overwrite = true)
        return mapOf("path" to copy.path)
    }

    /** Room for the update, as the installer will need it. */
    fun freeBytes(context: Context): Long = android.os.StatFs(context.filesDir.path).availableBytes

    /** Tells how far Android is with [sessionId], from 0 to 1. */
    private fun follow(context: Context, sessionId: Int) {
        val installer = context.packageManager.packageInstaller
        Handler(Looper.getMainLooper()).post {
            installer.registerSessionCallback(object : PackageInstaller.SessionCallback() {
                override fun onCreated(id: Int) {}
                override fun onBadgingChanged(id: Int) {}
                override fun onActiveChanged(id: Int, active: Boolean) {}
                override fun onProgressChanged(id: Int, progress: Float) {
                    if (id == sessionId) UpdateInstallReceiver.statusCallback?.invoke(mapOf("status" to "progress", "value" to progress.toDouble()))
                }
                override fun onFinished(id: Int, success: Boolean) {
                    if (id == sessionId) installer.unregisterSessionCallback(this)
                }
            })
        }
    }

    /** Copies the whole file, so never on the main thread. */
    fun installViaPackageInstaller(context: Context, apkPath: String, quiet: Boolean): Map<String, Any?> {
        if (!canRequestInstalls(context)) {
            return mapOf("started" to false, "needsPermission" to true)
        }
        val file = File(apkPath)
        if (!file.exists()) {
            return mapOf("started" to false, "error" to "APK file missing")
        }

        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(context.packageName)
            setSize(file.length())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                // Android still asks when it wants to; the app only says it need not.
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
        }

        // What an earlier try left behind would only take up room.
        for (old in installer.mySessions) {
            try { installer.abandonSession(old.sessionId) } catch (_: Exception) {}
        }
        val sessionId = installer.createSession(params)
        follow(context, sessionId)
        val session = installer.openSession(sessionId)
        try {
            session.openWrite("mybike_update.apk", 0, file.length()).use { out ->
                FileInputStream(file).use { input ->
                    val part = ByteArray(256 * 1024)
                    var done = 0L
                    while (true) {
                        val n = input.read(part)
                        if (n < 0) break
                        out.write(part, 0, n)
                        done += n
                        session.setStagingProgress(done.toFloat() / file.length())
                    }
                }
                session.fsync(out)
            }

            val callbackIntent = Intent(context, UpdateInstallReceiver::class.java)
                .putExtra(UpdateInstallReceiver.EXTRA_QUIET, quiet)
            val pendingFlags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_MUTABLE
            } else {
                PendingIntent.FLAG_UPDATE_CURRENT
            }
            val statusReceiver = PendingIntent.getBroadcast(context, sessionId, callbackIntent, pendingFlags)
            session.commit(statusReceiver.intentSender)
            return mapOf("started" to true, "sessionId" to sessionId)
        } catch (e: Exception) {
            try { session.abandon() } catch (_: Exception) {}
            return mapOf("started" to false, "error" to (e.message ?: "Installer commit failed"))
        } finally {
            session.close()
        }
    }

    @Suppress("DEPRECATION")
    private fun getPackageInfoWithCerts(pm: PackageManager, pkg: String): PackageInfo {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pm.getPackageInfo(pkg, PackageManager.GET_SIGNING_CERTIFICATES)
        } else {
            pm.getPackageInfo(pkg, PackageManager.GET_SIGNATURES)
        }
    }

    @Suppress("DEPRECATION")
    private fun getArchiveInfoWithCerts(pm: PackageManager, apkPath: String): PackageInfo? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            pm.getPackageArchiveInfo(apkPath, PackageManager.GET_SIGNING_CERTIFICATES)
        } else {
            pm.getPackageArchiveInfo(apkPath, PackageManager.GET_SIGNATURES)
        }
    }

    @Suppress("DEPRECATION")
    private fun extractCertSha256List(info: PackageInfo): List<String> {
        val md = MessageDigest.getInstance("SHA-256")
        val sigs = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signingInfo = info.signingInfo ?: return emptyList()
            if (signingInfo.hasMultipleSigners()) {
                signingInfo.apkContentsSigners
            } else {
                signingInfo.signingCertificateHistory
            }
        } else {
            info.signatures ?: emptyArray()
        }
        return sigs.map { sig ->
            md.digest(sig.toByteArray()).joinToString("") { "%02x".format(it) }
        }
    }
}
