package ke.co.gymcoach.app

import android.view.WindowManager.LayoutParams.FLAG_SECURE
import com.google.android.gms.wearable.MessageClient
import com.google.android.gms.wearable.PutDataRequest
import com.google.android.gms.wearable.Wearable
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var watchChannel: MethodChannel? = null

    // Taps on the Gym Coach watch app. Comes on the main thread.
    private val fromWatch = MessageClient.OnMessageReceivedListener { event ->
        if (event.path == WATCH_COMMAND) {
            watchChannel?.invokeMethod("command", String(event.data, Charsets.UTF_8))
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Called from lib/screen_guard.dart.
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "ke.co.gymcoach.app/screen")
            .setMethodCallHandler { call, result ->
                if (call.method == "blockCapture") {
                    if (call.arguments == true) {
                        window.addFlags(FLAG_SECURE)
                    } else {
                        window.clearFlags(FLAG_SECURE)
                    }
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }

        // Called from lib/watch_link.dart. The watch app is android/wear.
        watchChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "ke.co.gymcoach.app/watch",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                val json = call.arguments as? String
                if (call.method == "state" && json != null) {
                    // Kept by Wear OS, so a watch that connects later still
                    // gets it. Phones without a watch just don't send it.
                    val request = PutDataRequest.create(WATCH_STATE)
                        .setData(json.toByteArray(Charsets.UTF_8))
                        .setUrgent()
                    Wearable.getDataClient(applicationContext).putDataItem(request)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
        Wearable.getMessageClient(applicationContext).addListener(fromWatch)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        Wearable.getMessageClient(applicationContext).removeListener(fromWatch)
        watchChannel?.setMethodCallHandler(null)
        watchChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    private companion object {
        // The same paths are in android/wear.
        const val WATCH_STATE = "/gym-coach/workout"
        const val WATCH_COMMAND = "/gym-coach/command"
    }
}
