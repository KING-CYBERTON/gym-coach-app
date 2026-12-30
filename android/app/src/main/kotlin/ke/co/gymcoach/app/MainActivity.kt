package ke.co.gymcoach.app

import android.view.WindowManager.LayoutParams.FLAG_SECURE
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private var steps: StepCounter? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Called from lib/step_counter.dart.
        steps = StepCounter(this, flutterEngine.dartExecutor.binaryMessenger)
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
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        steps?.dispose()
        steps = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        steps?.onPermissionResult(requestCode, grantResults)
    }
}
