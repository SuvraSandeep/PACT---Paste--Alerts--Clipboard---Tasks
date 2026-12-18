package io.github.suvrasandeep.pact

import android.content.Intent
import android.database.Cursor
import android.net.Uri
import android.nfc.NdefMessage
import android.nfc.NdefRecord
import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.tech.Ndef
import android.provider.Settings
import android.os.Bundle
import android.os.Build
import android.os.SystemClock
import android.app.KeyguardManager
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import android.provider.OpenableColumns
import android.view.WindowManager
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.security.KeyStore
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class MainActivity : FlutterActivity() {
  private val wakeChannel = "pact/keep_screen_on"
  private val openTextChannel = "pact/open_text_file"
  private val webLinkChannel = "pact/web_link"
  private val vaultChannel = "pact/private_vault"
  private val systemChannel = "pact/system"
  private val vaultAlias = "pact_vault_key_v1"
  private val vaultPreferences = "pact_private_vault_v1"
  private var vaultUnlockedUntil = 0L
  private val pendingTextUris = ArrayDeque<Uri>()
  private val pendingWebLinks = ArrayDeque<String>()
  private var textMethodChannel: MethodChannel? = null
  private var webMethodChannel: MethodChannel? = null
  private var systemMethodChannel: MethodChannel? = null
  private var nfcScanActive = false

  override fun onPause() {
    super.onPause()
    stopSafeNdefScan()
  }

  override fun onCreate(savedInstanceState: Bundle?) {
    queueTextIntent(intent)
    queueWebLink(intent)
    super.onCreate(savedInstanceState)
  }

  override fun onNewIntent(intent: Intent) {
    super.onNewIntent(intent)
    setIntent(intent)
    if (queueTextIntent(intent)) {
      textMethodChannel?.invokeMethod("textAvailable", null)
    }
    if (queueWebLink(intent)) {
      webMethodChannel?.invokeMethod("linkAvailable", null)
    }
  }

  private fun queueWebLink(intent: Intent?): Boolean {
    if (intent?.action != Intent.ACTION_VIEW) return false
    val uri = intent.data ?: return false
    if (uri.scheme != "https" ||
        uri.host != "pact-web-preview.suvra-stg.workers.dev" ||
        uri.path != "/connect/v1" ||
        uri.port != -1 ||
        uri.userInfo != null) return false
    synchronized(pendingWebLinks) { pendingWebLinks.addLast(uri.toString()) }
    return true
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
    webMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, webLinkChannel)
    webMethodChannel?.setMethodCallHandler { call, result ->
      if (call.method != "takePending") {
        result.notImplemented()
      } else {
        val link = synchronized(pendingWebLinks) {
          if (pendingWebLinks.isEmpty()) null else pendingWebLinks.removeFirst()
        }
        result.success(link)
      }
    }
    MethodChannel(flutterEngine.dartExecutor.binaryMessenger, vaultChannel)
      .setMethodCallHandler { call, result ->
        when (call.method) {
          "available" -> result.success(vaultAvailable())
          "authenticate" -> {
            val reason = (call.argument<String>("reason") ?: "Unlock private folder").trim()
            authenticateDevice(reason.ifEmpty { "Unlock private folder" }, result)
          }
          "unlock" -> unlockVault(result)
          "save" -> {
            try {
              if (SystemClock.elapsedRealtime() >= vaultUnlockedUntil) {
                throw IllegalStateException("Vault locked. Unlock it again.")
              }
              val data = call.argument<String>("data")
                ?: throw IllegalArgumentException("Missing vault data.")
              if (data.toByteArray(Charsets.UTF_8).size > 256 * 1024) {
                throw IllegalArgumentException("Vault is too large.")
              }
              saveVault(data)
              result.success(null)
            } catch (error: Exception) {
              result.error("vault_save_failed", "Could not save vault. Unlock and try again.", null)
            }
          }
          "lock" -> {
            vaultUnlockedUntil = 0L
            result.success(null)
          }
          "secureScreen" -> {
            if (call.argument<Boolean>("enabled") == true) {
              window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
            } else {
              window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
            }
            result.success(null)
          }
          else -> result.notImplemented()
        }
      }
    textMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, openTextChannel)
    systemMethodChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, systemChannel)
    systemMethodChannel?.setMethodCallHandler { call, result ->
      when (call.method) {
        "openUrl" -> {
          val url = (call.argument<String>("url") ?: "").trim()
          val uri = Uri.parse(url)
          if (uri.scheme != "https" || uri.host.isNullOrEmpty()) {
            result.error("invalid_url", "Only HTTPS URLs can be opened.", null)
          } else {
            try {
              startActivity(Intent(Intent.ACTION_VIEW, uri))
              result.success(true)
            } catch (_: Exception) {
              result.success(false)
            }
          }
        }
        "shareText" -> {
          val text = call.argument<String>("text") ?: ""
          if (text.trim().isEmpty()) {
            result.success(false)
          } else {
            try {
              val share = Intent(Intent.ACTION_SEND).apply {
                type = "text/plain"
                putExtra(Intent.EXTRA_TEXT, text)
              }
              startActivity(Intent.createChooser(share, "Share PACT link"))
              result.success(true)
            } catch (_: Exception) {
              result.success(false)
            }
          }
        }
        "nfcStatus" -> {
          val adapter = NfcAdapter.getDefaultAdapter(this)
          result.success(
            mapOf(
              "supported" to (adapter != null),
              "enabled" to (adapter?.isEnabled == true),
            ),
          )
        }
        "openNfcSettings" -> {
          try {
            startActivity(Intent(Settings.ACTION_NFC_SETTINGS))
            result.success(true)
          } catch (_: Exception) {
            result.success(false)
          }
        }
        "startNdefScan" -> {
          val adapter = NfcAdapter.getDefaultAdapter(this)
          if (adapter == null || !adapter.isEnabled) {
            result.success(false)
          } else {
            nfcScanActive = true
            adapter.enableReaderMode(
              this,
              { tag -> handleSafeNdefTag(tag) },
              NfcAdapter.FLAG_READER_NFC_A or
                NfcAdapter.FLAG_READER_NFC_B or
                NfcAdapter.FLAG_READER_NFC_F or
                NfcAdapter.FLAG_READER_NFC_V,
              null,
            )
            result.success(true)
          }
        }
        "stopNdefScan" -> {
          stopSafeNdefScan()
          result.success(null)
        }
        else -> result.notImplemented()
      }
    }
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

  override fun onStop() {
    vaultUnlockedUntil = 0L
    super.onStop()
  }

  private fun vaultAvailable(): Boolean {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) return false
    val keyguard = getSystemService(Context.KEYGUARD_SERVICE) as KeyguardManager
    return keyguard.isDeviceSecure
  }

  private fun authenticateDevice(title: String, result: MethodChannel.Result) {
    if (!vaultAvailable()) {
      result.error("auth_unavailable", "Set a phone screen lock in Android Settings to use private folders.", null)
      return
    }
    val prompt = BiometricPrompt.Builder(this)
      .setTitle(title)
      .setSubtitle("Use your fingerprint or phone screen lock")
      .setAllowedAuthenticators(
        BiometricManager.Authenticators.BIOMETRIC_STRONG or
          BiometricManager.Authenticators.DEVICE_CREDENTIAL
      )
      .build()
    prompt.authenticate(
      android.os.CancellationSignal(),
      mainExecutor,
      object : BiometricPrompt.AuthenticationCallback() {
        override fun onAuthenticationSucceeded(authenticationResult: BiometricPrompt.AuthenticationResult) {
          result.success(true)
        }

        override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
          result.success(false)
        }
      }
    )
  }

  private fun unlockVault(result: MethodChannel.Result) {
    if (!vaultAvailable()) {
      result.error("vault_unavailable", "Use Android 11 or newer with a phone screen lock set.", null)
      return
    }
    val prompt = BiometricPrompt.Builder(this)
      .setTitle("Unlock PACT private vault")
      .setSubtitle("Use your fingerprint or phone screen lock")
      .setAllowedAuthenticators(
        BiometricManager.Authenticators.BIOMETRIC_STRONG or
          BiometricManager.Authenticators.DEVICE_CREDENTIAL
      )
      .build()
    prompt.authenticate(
      android.os.CancellationSignal(),
      mainExecutor,
      object : BiometricPrompt.AuthenticationCallback() {
        override fun onAuthenticationSucceeded(authenticationResult: BiometricPrompt.AuthenticationResult) {
          try {
            val data = readVault()
            vaultUnlockedUntil = SystemClock.elapsedRealtime() + 120_000L
            result.success(data)
          } catch (error: Exception) {
            vaultUnlockedUntil = 0L
            result.error("vault_read_failed", "Could not open vault. Your saved data was not changed.", null)
          }
        }

        override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
          vaultUnlockedUntil = 0L
          result.error("vault_auth_failed", "Vault remains locked.", null)
        }
      }
    )
  }

  private fun stopSafeNdefScan() {
    if (!nfcScanActive) return
    nfcScanActive = false
    try {
      NfcAdapter.getDefaultAdapter(this)?.disableReaderMode(this)
    } catch (_: Exception) {}
  }

  // Strictly NDEF-only smart tags (text/URI stickers). EMV / IsoDep payment cards are never read.
  private fun handleSafeNdefTag(tag: Tag) {
    if (!nfcScanActive) return
    val ndef = Ndef.get(tag)
    if (ndef == null) {
      runOnUiThread {
        stopSafeNdefScan()
        systemMethodChannel?.invokeMethod(
          "nfcTag",
          mapOf(
            "ok" to false,
            "error" to "Payment cards and raw ISO tags are not read for security. Only writable NDEF smart tags (text or URL stickers) are supported.",
          ),
        )
      }
      return
    }
    try {
      val msg: NdefMessage? = try {
        ndef.connect()
        ndef.ndefMessage ?: ndef.cachedNdefMessage
      } finally {
        try {
          ndef.close()
        } catch (_: Exception) {}
      }
      val lines = parseNdefRecords(msg)
      runOnUiThread {
        stopSafeNdefScan()
        if (lines.isEmpty()) {
          systemMethodChannel?.invokeMethod(
            "nfcTag",
            mapOf(
              "ok" to false,
              "error" to "No readable NDEF text or URL record found on this smart tag.",
            ),
          )
        } else {
          systemMethodChannel?.invokeMethod(
            "nfcTag",
            mapOf("ok" to true, "text" to lines.joinToString("\n")),
          )
        }
      }
    } catch (_: Exception) {
      runOnUiThread {
        stopSafeNdefScan()
        systemMethodChannel?.invokeMethod(
          "nfcTag",
          mapOf(
            "ok" to false,
            "error" to "Could not read NDEF smart tag. Keep tag steady and try again.",
          ),
        )
      }
    }
  }

  private fun parseNdefRecords(message: NdefMessage?): List<String> {
    if (message == null) return emptyList()
    val out = mutableListOf<String>()
    val uriPrefixes = arrayOf(
      "", "http://www.", "https://www.", "http://", "https://", "tel:", "mailto:",
      "ftp://anonymous:anonymous@", "ftp://ftp.", "ftps://", "sftp://", "smb://",
      "nfs://", "ftp://", "dav://", "news:", "telnet://", "imap:", "rtsp://",
      "urn:", "pop:", "sip:", "sips:", "tftp:", "btspp://", "btl2cap://",
      "btgoep://", "tcpobex://", "irdaobex://", "file://", "urn:epc:id:",
      "urn:epc:tag:", "urn:epc:pat:", "urn:epc:raw:", "urn:epc:", "urn:nfc:",
    )
    for (record in message.records) {
      val payload = record.payload ?: continue
      if (record.tnf == NdefRecord.TNF_WELL_KNOWN && record.type.contentEquals(NdefRecord.RTD_TEXT) && payload.isNotEmpty()) {
        val status = payload[0].toInt() and 0xFF
        val langLen = status and 0x3F
        if (1 + langLen <= payload.size) {
          val charset = if ((status and 0x80) == 0) Charsets.UTF_8 else Charsets.UTF_16
          val text = String(payload, 1 + langLen, payload.size - 1 - langLen, charset).trim()
          if (text.isNotEmpty()) out.add(text)
        }
      } else if (record.tnf == NdefRecord.TNF_WELL_KNOWN && record.type.contentEquals(NdefRecord.RTD_URI) && payload.size > 1) {
        val prefixIdx = payload[0].toInt() and 0xFF
        val prefix = if (prefixIdx < uriPrefixes.size) uriPrefixes[prefixIdx] else ""
        val uriBody = String(payload, 1, payload.size - 1, Charsets.UTF_8).trim()
        if (uriBody.isNotEmpty()) out.add("$prefix$uriBody")
      } else if (record.tnf == NdefRecord.TNF_ABSOLUTE_URI && payload.isNotEmpty()) {
        val uriText = String(payload, Charsets.UTF_8).trim()
        if (uriText.isNotEmpty()) out.add(uriText)
      }
    }
    return out
  }

  private fun vaultKey(): SecretKey {
    val keyStore = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
    (keyStore.getKey(vaultAlias, null) as? SecretKey)?.let { return it }
    val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
    generator.init(
      KeyGenParameterSpec.Builder(
        vaultAlias,
        KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT
      )
        .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
        .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
        .setKeySize(256)
        .setUserAuthenticationRequired(true)
        .setUserAuthenticationParameters(
          120,
          KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL
        )
        .build()
    )
    return generator.generateKey()
  }

  private fun readVault(): String {
    val encoded = getSharedPreferences(vaultPreferences, Context.MODE_PRIVATE)
      .getString("ciphertext", null) ?: return "[]"
    val bytes = Base64.decode(encoded, Base64.NO_WRAP)
    if (bytes.size < 29 || bytes[0] != 1.toByte()) throw IllegalStateException("Invalid vault data")
    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
    cipher.init(Cipher.DECRYPT_MODE, vaultKey(), GCMParameterSpec(128, bytes.copyOfRange(1, 13)))
    return String(cipher.doFinal(bytes.copyOfRange(13, bytes.size)), Charsets.UTF_8)
  }

  private fun saveVault(data: String) {
    val iv = ByteArray(12).also { SecureRandom().nextBytes(it) }
    val cipher = Cipher.getInstance("AES/GCM/NoPadding")
    cipher.init(Cipher.ENCRYPT_MODE, vaultKey(), GCMParameterSpec(128, iv))
    val encrypted = byteArrayOf(1) + iv + cipher.doFinal(data.toByteArray(Charsets.UTF_8))
    val encoded = Base64.encodeToString(encrypted, Base64.NO_WRAP)
    if (!getSharedPreferences(vaultPreferences, Context.MODE_PRIVATE)
        .edit().putString("ciphertext", encoded).commit()) {
      throw IllegalStateException("Vault storage failed")
    }
  }
}
