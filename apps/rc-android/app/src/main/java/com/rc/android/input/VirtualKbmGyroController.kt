package com.rc.android.input

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.view.Surface
import com.rc.android.nativebridge.RcNative

class VirtualKbmGyroController(
    context: Context,
    private val token: Long?,
    private val allowed: () -> Boolean,
) : SensorEventListener {
    private val manager = context.applicationContext.getSystemService(SensorManager::class.java)
    private val sensor = manager?.getDefaultSensor(Sensor.TYPE_GYROSCOPE)
    val hasGyroscope get() = sensor != null

    private var resumed = false
    private var active = false
    private var registered = false
    private var sensitivity = KBM_DEFAULT_GYRO_SENSITIVITY
    private var rotation = Surface.ROTATION_0
    private var previousNs = 0L

    fun start() { resumed = true; sync() }
    fun stop() { resumed = false; sync() }

    fun updateConfig(active: Boolean, sensitivity: Float, displayRotation: Int) {
        if (rotation != displayRotation) previousNs = 0L
        rotation = displayRotation
        this.active = active
        val changed = this.sensitivity != sensitivity
        this.sensitivity = sensitivity
        sync(changed)
    }

    private fun sync(changed: Boolean = false) {
        val id = token ?: return
        val gyro = sensor ?: return
        val enabled = active && resumed
        if (enabled == registered && !(enabled && changed)) return
        if (enabled && RcNative.setMouseGyro(id, true, sensitivity)) {
            if (!registered) {
                previousNs = 0L
                registered = manager.registerListener(this, gyro, SensorManager.SENSOR_DELAY_GAME)
                if (!registered) RcNative.setMouseGyro(id, false, sensitivity)
            }
        } else if (registered) {
            manager.unregisterListener(this)
            registered = false
            RcNative.setMouseGyro(id, false, sensitivity)
        }
    }

    override fun onSensorChanged(event: SensorEvent) {
        val id = token ?: return
        if (!registered || !allowed()) return
        val old = previousNs
        previousNs = event.timestamp
        if (old == 0L || event.timestamp <= old) return
        val v = event.values
        RcNative.nativeFeedGyro(id, v[0], v[1], v[2], (event.timestamp - old) * 1e-9f, rotation)
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) = Unit
}
