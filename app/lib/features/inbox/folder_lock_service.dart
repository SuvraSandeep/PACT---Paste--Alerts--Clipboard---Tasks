import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';

/// Platform abstraction for authenticating private locked folders and
/// protecting sensitive folder screens from screenshots where supported.
abstract class FolderLockService {
  Future<bool> get supportsDeviceAuth;
  Future<bool> authenticateWithDevice(String reason);
  Future<void> setSecureScreen(bool enabled);
}

class PlatformFolderLockService implements FolderLockService {
  const PlatformFolderLockService();

  static const _channel = MethodChannel('pact/private_vault');

  @override
  Future<bool> get supportsDeviceAuth async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('available') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<bool> authenticateWithDevice(String reason) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('authenticate', {
            'reason': reason,
          }) ??
          false;
    } on PlatformException {
      return false;
    }
  }

  @override
  Future<void> setSecureScreen(bool enabled) async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('secureScreen', {'enabled': enabled});
    } catch (_) {
      // Non-Android / unsupported channels safely ignore flag updates.
    }
  }
}

List<int> _derivePbkdf2Sha256(
  String passcode,
  List<int> saltBytes, {
  int iterations = 10000,
}) {
  final hmac = Hmac(sha256, utf8.encode(passcode));
  var u = hmac.convert(<int>[...saltBytes, 0, 0, 0, 1]).bytes;
  final result = List<int>.from(u, growable: false);
  for (var i = 1; i < iterations; i++) {
    u = hmac.convert(u).bytes;
    for (var j = 0; j < result.length; j++) {
      result[j] ^= u[j];
    }
  }
  return result;
}

/// Derives a versioned salted PBKDF2-HMAC-SHA256 hash (`v1:<saltB64>:<hashB64>`)
/// when a non-biometric folder passcode is used (e.g. on desktop).
Future<String> hashFolderPasscode(String passcode, {List<int>? salt}) async {
  final saltBytes =
      salt ??
      List<int>.generate(
        16,
        (_) => Random.secure().nextInt(256),
        growable: false,
      );
  final digest = _derivePbkdf2Sha256(passcode, saltBytes);
  return 'v1:${base64UrlEncode(saltBytes)}:${base64UrlEncode(digest)}';
}

/// Constant-time comparison against [stored] hash produced by [hashFolderPasscode].
Future<bool> verifyFolderPasscode(String passcode, String? stored) async {
  if (stored == null || stored.isEmpty) return false;
  final parts = stored.split(':');
  if (parts.length != 3 || parts[0] != 'v1') return false;
  try {
    final salt = base64Url.decode(parts[1]);
    final expected = base64Url.decode(parts[2]);
    final actual = _derivePbkdf2Sha256(passcode, salt);
    if (actual.length != expected.length) return false;
    var diff = 0;
    for (var i = 0; i < actual.length; i++) {
      diff |= actual[i] ^ expected[i];
    }
    return diff == 0;
  } catch (_) {
    return false;
  }
}
