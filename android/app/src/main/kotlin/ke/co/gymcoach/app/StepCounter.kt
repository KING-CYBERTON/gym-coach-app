package ke.co.gymcoach.app

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.os.Build
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

/**
 * The phone's own step counter, for walking exercises. Read from
 * lib/step_counter.dart. Needs no watch and no other app.
 *
 * The sensor keeps a running total since the phone last restarted, and keeps
 * counting while the screen is off, so the app only has to compare totals.
 */
class StepCounter(private val activity: Activity, messenger: BinaryMessenger) :
    SensorEventListener, EventChannel.StreamHandler {

    private val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val sensor: Sensor? = sensors.getDefaultSensor(Sensor.TYPE_STEP_COUNTER)
    private val methods = MethodChannel(messenger, "ke.co.gymcoach.app/steps")
    private val totals = EventChannel(messenger, "ke.co.gymcoach.app/steps/totals")
    private var sink: EventChannel.EventSink? = null
    private var asking: MethodChannel.Result? = null

    init {
        methods.setMethodCallHandler { call, result ->
            when (call.method) {
                "available" -> result.success(sensor != null)
                "allowed" -> result.success(sensor != null && allowed())
                "ask" -> ask(result)
                else -> result.notImplemented()
            }
        }
        totals.setStreamHandler(this)
    }

    // Before Android 10 the step counter needed no permission.
    private fun allowed() = Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
        activity.checkSelfPermission(Manifest.permission.ACTIVITY_RECOGNITION) ==
        PackageManager.PERMISSION_GRANTED

    private fun ask(result: MethodChannel.Result) {
        if (sensor == null) return result.success(false)
        if (allowed()) return result.success(true)
        asking?.success(false)
        asking = result
        activity.requestPermissions(arrayOf(Manifest.permission.ACTIVITY_RECOGNITION), REQUEST)
    }

    /** From MainActivity. */
    fun onPermissionResult(requestCode: Int, granted: IntArray) {
        if (requestCode != REQUEST) return
        asking?.success(granted.firstOrNull() == PackageManager.PERMISSION_GRANTED)
        asking = null
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        val s = sensor
        if (s == null || !allowed()) {
            events.error("unavailable", "The step counter can't be used", null)
            return
        }
        sink = events
        sensors.registerListener(this, s, SensorManager.SENSOR_DELAY_NORMAL)
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onSensorChanged(event: SensorEvent) {
        sink?.success(event.values[0].toLong())
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    fun dispose() {
        sensors.unregisterListener(this)
        sink = null
        asking?.success(false)
        asking = null
        methods.setMethodCallHandler(null)
        totals.setStreamHandler(null)
    }

    private companion object {
        const val REQUEST = 7301
    }
}
