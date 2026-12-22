package ke.co.gymcoach.app

import android.view.WindowManager.LayoutParams.FLAG_SECURE
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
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
    }
}
