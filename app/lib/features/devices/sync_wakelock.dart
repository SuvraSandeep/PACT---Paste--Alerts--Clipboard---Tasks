import 'dart:io';

import 'package:flutter/services.dart';

/// Lightweight screen keep-awake guard used strictly while active pairing or
/// sync is running on Android, preventing mid-transfer socket suspension.
class SyncWakelock {
  const SyncWakelock._();

  static const MethodChannel _channel = MethodChannel('pact/keep_screen_on');
  static int _depth = 0;

  static Future<void> acquire() async {
    _depth++;
    if (_depth == 1) {
      await _setEnabled(true);
    }
  }

  static Future<void> release() async {
    if (_depth <= 0) {
      _depth = 0;
      return;
    }
    _depth--;
    if (_depth == 0) {
      await _setEnabled(false);
    }
  }

  static Future<void> _setEnabled(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('setKeepScreenOn', {
        'enabled': enabled,
      });
    } on MissingPluginException {
      // Safe no-op in unit/widget test harnesses.
    } on PlatformException {
      // Do not fail sync if the host activity is backgrounded/unavailable.
    }
  }
}
