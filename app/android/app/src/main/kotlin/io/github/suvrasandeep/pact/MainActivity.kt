package io.github.suvrasandeep.pact

import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
  private val wakeChannel = "pact/keep_screen_on"
  private val openTextChannel = "pact/open_text_file"
  private val pendingTextUris = ArrayDeque<Uri>()
  private var textMethodChannel: MethodChannel? = null

  override fun onCreate(savedInstanceState: Bundle?) {
    queueTextIntent(intent)
    super.onCreate(savedInstanceState)
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    if (queueTextIntent(intent)) {
      textMethodChannel?.invokeMethod("textAvailable", null)
    }
  }

  private fun queueTextIntent(intent: Intent?): Boolean {
    if (intent?.action != Intent.ACTION_VIEW || intent.type != "text/plain") return false
    val uri = intent.data ?: return false
    if (uri.scheme != "content") return false
    synchronized(pendingTextUris) { pendingTextUris.addLast(uri) }
    return true
  }

  private fun readTextUri(uri: Uri): Map<String, Any> {
    val maxBytes = 80 * 1024
    val bytes = ByteArrayOutputStream()
    val buffer = ByteArray(8192)
    val stream = contentResolver.openInputStream(uri)
      ?: throw IllegalArgumentException("This text file cannot be opened.")
    stream.use { input ->
      while (true) {
        val count = input.read(buffer)
        if (count < 0) break
        if (bytes.size() + count > maxBytes) {
          throw IllegalArgumentException("This text file is too large for a PACT note.")
        }
        bytes.write(buffer, 0, count)
      }
    }
    val name = try {
      contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)
        ?.use { cursor: Cursor ->
          if (cursor.moveToFirst()) cursor.getString(0) else null
        }
    } catch (_: Exception) {
      null
    } ?: "opened.txt"
    return mapOf("name" to name, "bytes" to bytes.toByteArray())
  }

  override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
    super.configureFlutterEngine(flutterEngine)
    textMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, openTextChannel)
    textMethodChannel?.setMethodCallHandler { call, result ->
      if (call.method != "takePending") {
        result.notImplemented()
      } else {
        val uri = synchronized(pendingTextUris) {
          if (pendingTextUris.isEmpty()) null else pendingTextUris.removeFirst()
        }
        if (uri == null) {
          result.success(null)
        } else {
          Thread {
            try {
              val opened = readTextUri(uri)
              runOnUiThread { result.success(opened) }
            } catch (error: Exception) {
              runOnUiThread {
                result.error("open_text_failed", error.message ?: "Could not open this text file.", null)
              }
            }
          }.start()
        }
      }
    }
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
