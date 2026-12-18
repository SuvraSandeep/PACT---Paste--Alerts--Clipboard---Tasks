import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

class NfcStatus {
  const NfcStatus({required this.supported, required this.enabled});

  final bool supported;
  final bool enabled;
}

class NfcTagScanResult {
  const NfcTagScanResult({required this.text, this.errorMessage});

  final String? text;
  final String? errorMessage;
}

abstract class PactSystemBridge {
  Future<bool> openHttpsUrl(String url);
  Future<bool> shareText(String text);
  Future<NfcStatus> nfcStatus();
  Future<bool> openNfcSettings();
  Future<bool> startNdefScan(void Function(NfcTagScanResult result) onTag);
  Future<void> stopNdefScan();
}

class PlatformSystemBridge implements PactSystemBridge {
  PlatformSystemBridge();

  static const _channel = MethodChannel('pact/system');
  void Function(NfcTagScanResult)? _onTag;
  bool _listening = false;

  void _ensureHandler() {
    if (_listening) return;
    _listening = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'nfcTag') {
        final map = call.arguments as Map?;
        final ok = map?['ok'] == true;
        final text = map?['text'] as String?;
        final err = map?['error'] as String?;
        _onTag?.call(
          NfcTagScanResult(text: ok ? text : null, errorMessage: err),
        );
      }
    });
  }

  @override
  Future<bool> openHttpsUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.scheme != 'https' || uri.host.isEmpty) {
      return false;
    }
    if (Platform.isAndroid) {
      try {
        return await _channel.invokeMethod<bool>('openUrl', {'url': url}) ??
            false;
      } catch (_) {
        return false;
      }
    }
    if (Platform.isWindows) {
      try {
        await Process.start('cmd', ['/c', 'start', '', url]);
        return true;
      } catch (_) {
        return false;
      }
    }
    return false;
  }

  @override
  Future<bool> shareText(String text) async {
    if (text.trim().isEmpty) return false;
    if (Platform.isAndroid) {
      try {
        return await _channel.invokeMethod<bool>('shareText', {'text': text}) ??
            false;
      } catch (_) {
        return false;
      }
    }
    await Clipboard.setData(ClipboardData(text: text));
    return true;
  }

  @override
  Future<NfcStatus> nfcStatus() async {
    if (!Platform.isAndroid) {
      return const NfcStatus(supported: false, enabled: false);
    }
    try {
      final raw = await _channel.invokeMapMethod<String, dynamic>('nfcStatus');
      return NfcStatus(
        supported: raw?['supported'] == true,
        enabled: raw?['enabled'] == true,
      );
    } catch (_) {
      return const NfcStatus(supported: false, enabled: false);
    }
  }

  @override
  Future<bool> openNfcSettings() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('openNfcSettings') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> startNdefScan(
    void Function(NfcTagScanResult result) onTag,
  ) async {
    if (!Platform.isAndroid) return false;
    _ensureHandler();
    _onTag = onTag;
    try {
      return await _channel.invokeMethod<bool>('startNdefScan') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<void> stopNdefScan() async {
    _onTag = null;
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('stopNdefScan');
    } catch (_) {}
  }
}
