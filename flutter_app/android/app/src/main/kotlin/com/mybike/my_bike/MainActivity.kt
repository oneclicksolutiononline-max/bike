package com.mybike.my_bike

import android.content.Context
import android.content.Intent
import android.net.ConnectivityManager
import android.location.Address
import android.location.Geocoder
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.PowerManager
import android.provider.Settings
import androidx.activity.result.IntentSenderRequest
import androidx.activity.result.contract.ActivityResultContracts
import com.google.android.gms.auth.api.identity.GetPhoneNumberHintIntentRequest
import com.google.android.gms.auth.api.identity.Identity
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.Locale

class MainActivity : FlutterFragmentActivity() {

    companion object {
        const val ACTION_END_RIDE = "com.mybike.my_bike.action.END_RIDE"
        const val ACTION_LENT = "com.mybike.my_bike.action.LENT"
        const val ACTION_START = "com.mybike.my_bike.action.START_TRIP"
        const val ACTION_JOURNEY = "com.mybike.my_bike.action.JOURNEY"
    }

    private var endRideRequested = false
    private var lentChannel: MethodChannel? = null
    private var journeyChannel: MethodChannel? = null
    private var widgetChannel: MethodChannel? = null

    /** The button of the widget was tapped, and nobody has asked for it yet. */
    private var startWanted = false

    private var numberAsked: MethodChannel.Result? = null
    private val numberPicker = registerForActivityResult(ActivityResultContracts.StartIntentSenderForResult()) { r ->
        val number = try {
            if (r.resultCode == RESULT_OK) Identity.getSignInClient(this).getPhoneNumberFromIntent(r.data) else null
        } catch (_: Exception) {
            null
        }
        numberSaid(number, shown = true)
    }

    private fun numberSaid(number: String?, shown: Boolean) {
        numberAsked?.success(mapOf("number" to number, "shown" to shown))
        numberAsked = null
    }

    /** Google shows the numbers of the SIMs in this phone; the app gets only the one that is tapped. */
    private fun askNumber(result: MethodChannel.Result) {
        numberSaid(null, shown = true)
        numberAsked = result
        try {
            Identity.getSignInClient(this).getPhoneNumberHintIntent(GetPhoneNumberHintIntentRequest.builder().build())
                .addOnSuccessListener {
                    try {
                        numberPicker.launch(IntentSenderRequest.Builder(it.intentSender).build())
                    } catch (_: Exception) {
                        numberSaid(null, shown = false)
                    }
                }
                .addOnFailureListener { numberSaid(null, shown = false) }
        } catch (_: Exception) {
            numberSaid(null, shown = false)
        }
    }

    private var pdfAsked: MethodChannel.Result? = null
    private val pdfPicker = registerForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        val asked = pdfAsked
        pdfAsked = null
        if (uri == null) asked?.success(null) else if (asked != null) apart(asked) { takenPdf(uri) }
    }

    /** Copies the chosen file, because the way to it ends with this visit. Nothing larger than the server takes. */
    private fun takenPdf(uri: Uri): Map<String, Any?> {
        val folder = File(cacheDir, "picked").apply { mkdirs() }
        folder.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 86_400_000 }?.forEach { it.delete() }
        val copy = File(folder, "${java.util.UUID.randomUUID()}.pdf")
        var size = 0L
        contentResolver.openInputStream(uri)?.use { from ->
            copy.outputStream().use { to ->
                val part = ByteArray(64 * 1024)
                while (true) {
                    val n = from.read(part)
                    if (n < 0) break
                    size += n
                    if (size > 10L * 1024 * 1024) break
                    to.write(part, 0, n)
                }
            }
        }
        if (size > 10L * 1024 * 1024) {
            copy.delete()
            return mapOf("large" to true)
        }
        return mapOf("path" to copy.path)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        UpdatedReceiver.opened(this)
        noteIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        noteIntent(intent)
    }

    private fun noteIntent(intent: Intent?) {
        if (intent?.action == ACTION_LENT) lentChannel?.invokeMethod("opened", null)
        if (intent?.action == ACTION_START) {
            startWanted = true
            widgetChannel?.invokeMethod("start", null)
        }
        if (intent?.action == ACTION_JOURNEY) journeyChannel?.invokeMethod("opened", null)
        if (intent?.action != ACTION_END_RIDE) return
        endRideRequested = true
        RideLocationService.eventListener?.invoke(mapOf("type" to "end_requested"))
    }

    /** Work with a large file, away from the thread that draws. */
    private fun apart(result: MethodChannel.Result, work: () -> Map<String, Any?>) {
        Thread {
            val answer = try { work() } catch (e: Exception) { mapOf("started" to false, "valid" to false, "error" to (e.message ?: "")) }
            runOnUiThread { result.success(answer) }
        }.start()
    }

    /** Short name of a place, from Android's own geocoder: no key needed. */
    private fun placeName(lat: Double, lng: Double, done: (String?) -> Unit) {
        if (!Geocoder.isPresent()) return done(null)
        fun name(a: Address?): String? =
            listOfNotNull(a?.subLocality, a?.locality, a?.subAdminArea).firstOrNull { it.isNotBlank() }
        val geocoder = Geocoder(this, Locale.ENGLISH)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            geocoder.getFromLocation(lat, lng, 1, object : Geocoder.GeocodeListener {
                override fun onGeocode(addresses: MutableList<Address>) {
                    runOnUiThread { done(name(addresses.firstOrNull())) }
                }

                override fun onError(errorMessage: String?) {
                    runOnUiThread { done(null) }
                }
            })
        } else {
            Thread {
                @Suppress("DEPRECATION")
                val found = try {
                    name(geocoder.getFromLocation(lat, lng, 1)?.firstOrNull())
                } catch (_: Exception) {
                    null
                }
                runOnUiThread { done(found) }
            }.start()
        }
    }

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
                "words" -> {
                    RideLocationService.setWords(this, call.arguments as? Map<*, *> ?: emptyMap<Any, Any>())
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
                "fixesSince" -> {
                    val rideId = call.argument<String>("ride_id") ?: ""
                    val after = (call.argument<Number>("after_ms") ?: 0).toLong()
                    Thread {
                        val fixes = try {
                            RideLocationService.readFixes(applicationContext, rideId, after)
                        } catch (_: Exception) {
                            emptyList()
                        }
                        runOnUiThread { result.success(fixes) }
                    }.start()
                }
                "clearFixes" -> {
                    RideLocationService.fixLog(this, call.argument<String>("ride_id") ?: "").delete()
                    result.success(true)
                }
                "takeEndRequest" -> {
                    result.success(endRideRequested)
                    endRideRequested = false
                }
                "deviceName" -> {
                    val maker = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
                    result.success(if (Build.MODEL.startsWith(maker, ignoreCase = true)) Build.MODEL else "$maker ${Build.MODEL}")
                }
                "placeName" -> {
                    val lat = (call.argument<Number>("lat") ?: 0).toDouble()
                    val lng = (call.argument<Number>("lng") ?: 0).toDouble()
                    placeName(lat, lng) { result.success(it) }
                }
                "batteryUnrestricted" -> {
                    val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                    result.success(pm.isIgnoringBatteryOptimizations(packageName))
                }
                // Battery Saver can switch the satellites off together with the screen.
                "saverHoldsBack" -> {
                    val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                    result.success(
                        Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && pm.isPowerSaveMode &&
                            pm.locationPowerSaveMode != PowerManager.LOCATION_MODE_NO_CHANGE
                    )
                }
                "openSaver" -> {
                    try {
                        startActivity(Intent(Settings.ACTION_BATTERY_SAVER_SETTINGS))
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                "askBatteryUnrestricted" -> {
                    try {
                        startActivity(Intent(
                            Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS,
                            Uri.parse("package:$packageName"),
                        ))
                        result.success(true)
                    } catch (_: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }

        // A vehicle that someone lent to the person with this phone.
        lentChannel = MethodChannel(messenger, "com.mybike.my_bike/lent").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> {
                        result.success(LinkActivity.pending)
                        LinkActivity.pending = null
                    }
                    "state" -> result.success(LentService.state(this@MainActivity))
                    "start" -> {
                        val given = call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()
                        if (!LentQueue.isToken(given["token"] as? String) || !LentQueue.isKey(given["key"] as? String)) return@setMethodCallHandler result.success(false)
                        val edit = LentService.prefs(this@MainActivity).edit()
                        // What is left of an earlier trip must not go to this one.
                        if (LentService.prefs(this@MainActivity).getString("token", null) != given["token"]) LentService.forget(this@MainActivity)
                        for (k in listOf("token", "key", "base", "owner", "vehicle", "person")) edit.putString(k, given[k] as? String)
                        for ((k, v) in given["words"] as? Map<*, *> ?: emptyMap<Any, Any>()) edit.putString("w_$k", v as? String)
                        edit.putLong("started_at", (given["started_at"] as? Number ?: System.currentTimeMillis()).toLong())
                        edit.remove("over").apply()
                        val go = Intent(this@MainActivity, LentService::class.java)
                        result.success(try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) startForegroundService(go) else startService(go)
                            true
                        } catch (_: Exception) {
                            false
                        })
                    }
                    "ended" -> {
                        if (LentService.running) {
                            try { startService(Intent(this@MainActivity, LentService::class.java).setAction(LentService.ACTION_ENDED)) } catch (_: Exception) { }
                        } else {
                            LentService.forget(this@MainActivity)
                        }
                        result.success(true)
                    }
                    "forget" -> {
                        if (!LentService.running) LentService.forget(this@MainActivity)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // The vehicle without what stands behind it.
        MethodChannel(messenger, "com.mybike.my_bike/studio").setMethodCallHandler { call, result ->
            val from = call.argument<String>("from")
            val to = call.argument<String>("to")
            if (call.method == "cut" && from != null && to != null) CutOut.make(this, from, to) { result.success(it) }
            else result.notImplemented()
        }

        // Help after a crash.
        MethodChannel(messenger, "com.mybike.my_bike/help").setMethodCallHandler { call, result ->
            when (call.method) {
                "set" -> {
                    CrashHelp.set(applicationContext, call.arguments as? Map<*, *>)
                    if (RideLocationService.isRunning && !RideLocationService.isPaused) CrashHelp.watch(applicationContext)
                    result.success(true)
                }
                "state" -> result.success(CrashHelp.state(applicationContext))
                "try" -> {
                    CrashHelp.begin(this, true)
                    result.success(true)
                }
                "fine" -> {
                    CrashHelp.fine(applicationContext)
                    result.success(true)
                }
                "trySms" -> {
                    CrashHelp.trySms(applicationContext)
                    result.success(true)
                }
                "allowScreen" -> {
                    if (Build.VERSION.SDK_INT >= 34) {
                        try {
                            startActivity(Intent(Settings.ACTION_MANAGE_APP_USE_FULL_SCREEN_INTENT, Uri.fromParts("package", packageName, null)))
                        } catch (_: Exception) {
                        }
                    }
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }

        // The widget on the phone's home screen.
        widgetChannel = MethodChannel(messenger, "com.mybike.my_bike/widget").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "tell" -> {
                        BikeWidget.tell(applicationContext, call.arguments as? Map<*, *>)
                        result.success(true)
                    }
                    // Whether Android would draw it: a home screen allows only some kinds of parts.
                    "draws" -> result.success(try { BikeWidget.view(applicationContext, true).apply(applicationContext, null) != null } catch (_: Exception) { false })
                    "there" -> result.success(BikeWidget.there(applicationContext))
                    "offer" -> result.success(try { BikeWidget.offer(applicationContext) } catch (_: Exception) { false })
                    "takeStart" -> {
                        result.success(startWanted)
                        startWanted = false
                    }
                    else -> result.notImplemented()
                }
            }
        }

        // The travel history.
        journeyChannel = MethodChannel(messenger, "com.mybike.my_bike/journeys").apply {
            setMethodCallHandler { call, result ->
                val c = applicationContext
                when (call.method) {
                    "state" -> result.success(mapOf(
                        "on" to JourneyLog.on(c), "may" to JourneyReceiver.mayRun(c), "running" to (JourneyService.running != 0L),
                        "paused_until" to JourneyLog.prefs(c).getLong("paused_until", 0), "refused_at" to JourneyLog.prefs(c).getLong("refused_at", 0),
                    ))
                    "on" -> {
                        val edit = JourneyLog.prefs(c).edit().putBoolean("on", true).remove("paused_until").remove("refused_at")
                        for ((k, v) in call.arguments as? Map<*, *> ?: emptyMap<Any, Any>()) edit.putString("w_$k", v as? String)
                        edit.apply()
                        var said = false
                        JourneyReceiver.listen(c) { ok ->
                            if (!said) {
                                said = true
                                if (!ok) JourneyLog.prefs(c).edit().putBoolean("on", false).apply()
                                result.success(ok)
                            }
                        }
                    }
                    "off" -> {
                        JourneyReceiver.stop(c)
                        JourneyLog.prefs(c).edit().putBoolean("on", false).remove("places").apply()
                        stopService(Intent(c, JourneyService::class.java))
                        result.success(true)
                    }
                    "pause" -> {
                        JourneyLog.prefs(c).edit().putLong("paused_until", if (call.arguments == true) JourneyService.midnight() else 0).apply()
                        result.success(true)
                    }
                    "finished" -> Thread {
                        val all = try { JourneyLog.finished(c) } catch (_: Exception) { emptyList() }
                        runOnUiThread { result.success(all) }
                    }.start()
                    // What the phone does by itself when it notices a vehicle, and when one is there.
                    "begin" -> {
                        JourneyService.begin(c)
                        result.success(true)
                    }
                    "end" -> {
                        if (JourneyService.running != 0L) startService(JourneyService.ending(c))
                        result.success(true)
                    }
                    "taken" -> {
                        JourneyLog.taken(c, (call.arguments as? Number ?: 0).toLong())
                        (getSystemService(Context.NOTIFICATION_SERVICE) as android.app.NotificationManager).cancel(JourneyService.NOTE_ASK)
                        result.success(true)
                    }
                    "forget" -> {
                        JourneyReceiver.stop(c)
                        stopService(Intent(c, JourneyService::class.java))
                        JourneyLog.forget(c)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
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
                    apart(result) { AppUpdaterBridge.verifyApkFile(this, path, appId, vc, signer) }
                }
                "installApk" -> {
                    val path = call.argument<String>("path") ?: ""
                    val quiet = call.argument<Boolean>("quiet") ?: false
                    // My Bike is closed by its own update. What it then says is kept ready here.
                    UpdatedReceiver.expect(this, call.argument<String>("doneTitle"), call.argument<String>("doneText"))
                    apart(result) { AppUpdaterBridge.installViaPackageInstaller(this, path, quiet) }
                }
                // The small update: what is on this phone, and the new file made from it.
                "ownSha256" -> apart(result) { mapOf("sha256" to PatchFile.sha256(File(applicationInfo.sourceDir))) }
                "applyPatch" -> {
                    val patch = File(call.argument<String>("patch") ?: "")
                    val out = File(call.argument<String>("out") ?: "")
                    apart(result) { mapOf("sha256" to PatchFile.apply(File(applicationInfo.sourceDir), patch, out)) }
                }
                "ownFile" -> apart(result) { AppUpdaterBridge.ownFile(this) }
                "faults" -> apart(result) { mapOf("faults" to Faults.take(this), "android" to Build.VERSION.RELEASE) }
                "canShelve" -> result.success(BackupShelf.possible)
                "shelveBackup" -> {
                    val from = File(call.argument<String>("path") ?: "")
                    val name = call.argument<String>("name") ?: ""
                    apart(result) { mapOf("saved" to BackupShelf.put(this, from, name)) }
                }
                "freeBytes" -> result.success(AppUpdaterBridge.freeBytes(this))
                "simNumber" -> askNumber(result)
                "pickPdf" -> {
                    pdfAsked?.success(null)
                    pdfAsked = result
                    try {
                        pdfPicker.launch(arrayOf("application/pdf"))
                    } catch (_: Exception) {
                        pdfAsked = null
                        result.success(mapOf("none" to true))
                    }
                }
                "openExternalUrl" -> {
                    val url = call.argument<String>("url") ?: ""
                    try {
                        val uri = Uri.parse(url)
                        // The dialler and the message app open with it filled in; nothing is called or sent.
                        val action = when (uri.scheme) {
                            "tel" -> Intent.ACTION_DIAL
                            "smsto" -> Intent.ACTION_SENDTO
                            else -> Intent.ACTION_VIEW
                        }
                        val intent = Intent(action, uri).apply {
                            call.argument<String>("text")?.let { putExtra("sms_body", it) }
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
