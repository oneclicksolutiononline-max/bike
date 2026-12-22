package com.mybike.my_bike

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.net.Uri
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity() {

    private val gpsMethodChannel = "com.mybike.my_bike/gps"
    private val gpsEventChannel = "com.mybike.my_bike/gps_events"
    private val updaterMethodChannel = "com.mybike.my_bike/updater"
    private val updaterEventChannel = "com.mybike.my_bike/updater_events"

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger

        EventChannel(messenger, gpsEventChannel).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                RideLocationService.eventListener = { payload ->
                    runOnUiThread { events?.success(payload) }
                }
            }

            override fun onCancel(arguments: Any?) {
                RideLocationService.eventListener = null
            }
        })

        MethodChannel(messenger, gpsMethodChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    val rideId = call.argument<String>("ride_id") ?: ""
                    val distM = (call.argument<Number>("distance_m") ?: 0).toLong()
                    val elapsedSec = (call.argument<Number>("elapsed_sec") ?: 0).toLong()
                    val intent = Intent(this, RideLocationService::class.java).apply {
                        action = RideLocationService.ACTION_START
                        putExtra(RideLocationService.EXTRA_RIDE_ID, rideId)
                        putExtra(RideLocationService.EXTRA_DISTANCE_M, distM)
                        putExtra(RideLocationService.EXTRA_ELAPSED_SEC, elapsedSec)
                    }
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                        startForegroundService(intent)
                    } else {
                        startService(intent)
                    }
                    result.success(true)
                }
                "pause" -> {
                    startService(Intent(this, RideLocationService::class.java).apply {
                        action = RideLocationService.ACTION_PAUSE
                    })
                    result.success(true)
                }
                "resume" -> {
                    startService(Intent(this, RideLocationService::class.java).apply {
                        action = RideLocationService.ACTION_RESUME
                    })
                    result.success(true)
                }
                "stop" -> {
                    startService(Intent(this, RideLocationService::class.java).apply {
                        action = RideLocationService.ACTION_STOP
                    })
                    result.success(true)
                }
                "updateNotification" -> {
                    val distM = (call.argument<Number>("distance_m") ?: 0).toLong()
                    val elapsedSec = (call.argument<Number>("elapsed_sec") ?: 0).toLong()
                    val paused = call.argument<Boolean>("paused") ?: false
                    startService(Intent(this, RideLocationService::class.java).apply {
                        action = RideLocationService.ACTION_UPDATE_TEXT
                        putExtra(RideLocationService.EXTRA_DISTANCE_M, distM)
                        putExtra(RideLocationService.EXTRA_ELAPSED_SEC, elapsedSec)
                        putExtra(RideLocationService.EXTRA_PAUSED, paused)
                    })
                    result.success(true)
                }
                "status" -> {
                    result.success(mapOf(
                        "running" to RideLocationService.isRunning,
                        "paused" to RideLocationService.isPaused,
                        "ride_id" to RideLocationService.activeRideId,
                    ))
                }
                else -> result.notImplemented()
            }
        }

        EventChannel(messenger, updaterEventChannel).setStreamHandler(object : EventChannel.StreamHandler {
            override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                UpdateInstallReceiver.statusCallback = { payload ->
                    runOnUiThread { events?.success(payload) }
                }
            }

            override fun onCancel(arguments: Any?) {
                UpdateInstallReceiver.statusCallback = null
            }
        })

        MethodChannel(messenger, updaterMethodChannel).setMethodCallHandler { call, result ->
            when (call.method) {
                "installedInfo" -> {
                    result.success(AppUpdaterBridge.getInstalledInfo(this))
                }
                "isMetered" -> {
                    val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
                    result.success(cm.isActiveNetworkMetered)
                }
                "canRequestInstalls" -> {
                    result.success(AppUpdaterBridge.canRequestInstalls(this))
                }
                "openUnknownSourcesSettings" -> {
                    AppUpdaterBridge.openUnknownSourcesSettings(this)
                    result.success(true)
                }
                "verifyApk" -> {
                    val path = call.argument<String>("path") ?: ""
                    val appId = call.argument<String>("expectedAppId") ?: packageName
                    val vc = (call.argument<Number>("expectedVersionCode") ?: 0).toLong()
                    val signer = call.argument<String>("expectedSignerSha256")
                    result.success(AppUpdaterBridge.verifyApkFile(this, path, appId, vc, signer))
                }
                "installApk" -> {
                    val path = call.argument<String>("path") ?: ""
                    result.success(AppUpdaterBridge.installViaPackageInstaller(this, path))
                }
                "openExternalUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    try {
                        val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url)).apply {
                            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        }
                        startActivity(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }
}
