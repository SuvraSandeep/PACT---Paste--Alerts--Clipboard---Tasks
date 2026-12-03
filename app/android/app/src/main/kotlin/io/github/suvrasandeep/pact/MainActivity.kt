package io.github.suvrasandeep.pact

import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
  private val wakeChannel = "pact/keep_screen_on"

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, wakeChannel)
      .setMethodCallHandler { call, result ->
        if (call.method == "setKeepScreenOn") {
          val enabled = call.argument<Boolean>("enabled") == true
          runOnUiThread {
            if (enabled) {
              window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            } else {
              window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
            }
          }
          result.success(null)
        } else {
          result.notImplemented()
        }
      }
  }
}
