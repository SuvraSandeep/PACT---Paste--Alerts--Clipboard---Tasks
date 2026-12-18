import 'package:flutter/services.dart';

/// A verified Android App Link is only a pairing request. The relay and the
/// owner still verify the challenge and matching safety code before approval.
abstract interface class IncomingWebLinks {
  void listen(void Function() onAvailable);
  Future<String?> takePending();
  void dispose();
}

class AndroidWebLinkService implements IncomingWebLinks {
  AndroidWebLinkService() : _channel = const MethodChannel('pact/web_link');

  final MethodChannel _channel;
  void Function()? _onAvailable;

  @override
  void listen(void Function() onAvailable) {
    _onAvailable = onAvailable;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'linkAvailable') _onAvailable?.call();
    });
  }

  @override
  Future<String?> takePending() => _channel.invokeMethod<String>('takePending');

  @override
  void dispose() {
    _onAvailable = null;
    _channel.setMethodCallHandler(null);
  }
}
