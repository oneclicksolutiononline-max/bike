package com.mybike.my_bike

import android.Manifest
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.ContextCompat
import com.google.android.gms.location.ActivityRecognition
import com.google.android.gms.location.ActivityTransition
import com.google.android.gms.location.ActivityTransitionRequest
import com.google.android.gms.location.ActivityTransitionResult
import com.google.android.gms.location.CurrentLocationRequest
import com.google.android.gms.location.DetectedActivity
import com.google.android.gms.location.LocationServices
import com.google.android.gms.location.Priority

/**
 * The phone's own motion sensing says when one begins to walk, stands still or gets into a vehicle.
 * Nothing runs in between, so it costs next to no battery. Only while the person has switched it on.
 */
class JourneyReceiver : BroadcastReceiver() {

    companion object {
        private const val ACTION = "com.mybike.my_bike.action.MOVED"

        private fun allowed(c: Context, permission: String) =
            ContextCompat.checkSelfPermission(c, permission) == PackageManager.PERMISSION_GRANTED

        fun mayRun(c: Context): Boolean =
            (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
                (allowed(c, Manifest.permission.ACTIVITY_RECOGNITION) && allowed(c, Manifest.permission.ACCESS_BACKGROUND_LOCATION))) &&
                allowed(c, Manifest.permission.ACCESS_FINE_LOCATION)

        private fun pending(c: Context): PendingIntent = PendingIntent.getBroadcast(
            c, 31, Intent(c, JourneyReceiver::class.java).setAction(ACTION),
            // Play services writes what happened into it.
            PendingIntent.FLAG_UPDATE_CURRENT or (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0),
        )

        fun listen(c: Context, done: (Boolean) -> Unit = {}) {
            if (!mayRun(c)) return done(false)
            val both = listOf(ActivityTransition.ACTIVITY_TRANSITION_ENTER, ActivityTransition.ACTIVITY_TRANSITION_EXIT)
            val moves = listOf(DetectedActivity.IN_VEHICLE, DetectedActivity.ON_BICYCLE, DetectedActivity.WALKING, DetectedActivity.STILL)
                .flatMap { a -> both.map { ActivityTransition.Builder().setActivityType(a).setActivityTransition(it).build() } }
            try {
                ActivityRecognition.getClient(c).requestActivityTransitionUpdates(ActivityTransitionRequest(moves), pending(c))
                    .addOnSuccessListener { done(true) }.addOnFailureListener { done(false) }
            } catch (_: SecurityException) {
                // The permission was taken back in the settings of the phone.
                done(false)
            } catch (_: Exception) {
                done(false)
            }
        }

        fun stop(c: Context) {
            try {
                ActivityRecognition.getClient(c).removeActivityTransitionUpdates(pending(c))
            } catch (_: SecurityException) {
                // Without the permission nothing is told any more either.
            } catch (_: Exception) {
            }
        }
    }

    override fun onReceive(context: Context, intent: Intent) {
        val c = context.applicationContext
        if (!JourneyLog.on(c)) return
        // After a restart or an update the phone has forgotten whom to tell.
        if (intent.action == Intent.ACTION_BOOT_COMPLETED || intent.action == Intent.ACTION_MY_PACKAGE_REPLACED) return listen(c)
        if (intent.action != ACTION || !ActivityTransitionResult.hasResult(intent)) return
        val last = ActivityTransitionResult.extractResult(intent)?.transitionEvents?.lastOrNull() ?: return
        val enter = last.transitionType == ActivityTransition.ACTIVITY_TRANSITION_ENTER
        val vehicle = last.activityType == DetectedActivity.IN_VEHICLE || last.activityType == DetectedActivity.ON_BICYCLE
        when {
            vehicle && enter -> if (!JourneyLog.paused(c)) JourneyService.begin(c)
            vehicle -> JourneyService.gotOut()
            enter -> {
                if (last.activityType == DetectedActivity.WALKING) JourneyService.gotOut()
                notePlace(c, if (last.activityType == DetectedActivity.WALKING) "walk" else "still")
            }
        }
    }

    private fun notePlace(c: Context, kind: String) {
        if (JourneyService.running != 0L || JourneyLog.paused(c) || !mayRun(c)) return
        val wait = goAsync()
        try {
            LocationServices.getFusedLocationProviderClient(c).getCurrentLocation(
                CurrentLocationRequest.Builder().setPriority(Priority.PRIORITY_HIGH_ACCURACY).setMaxUpdateAgeMillis(60_000).setDurationMillis(8_000).build(), null,
            ).addOnCompleteListener { task ->
                if (task.isSuccessful) task.result?.let {
                    JourneyLog.addPlace(c, kind, JourneyMath.P(it.time, it.latitude, it.longitude, it.accuracy, if (it.hasSpeed()) it.speed else -1f))
                }
                wait.finish()
            }
        } catch (_: SecurityException) {
            wait.finish()
        }
    }
}
