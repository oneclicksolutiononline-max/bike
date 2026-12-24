package com.mybike.my_bike

import android.app.Application

/** Every part of My Bike runs in this one process: the app itself, a trip with the screen off, the widget. */
class BikeApp : Application() {
    override fun onCreate() {
        super.onCreate()
        Faults.listen(this)
    }
}
