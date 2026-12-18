import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

class VaultItem {
  const VaultItem({
    required this.id,
    required this.title,
    required this.username,
    required this.password,
    required this.website,
    required this.details,
  });

  final String id;
  final String title;
  final String username;
  final String password;
  final String website;
  final String details;

  bool get isLogin => password.isNotEmpty;

  Map<String, String> toJson() => {
    'id': id,
    'title': title,
    'username': username,
    'password': password,
    'website': website,
    'details': details,
  };

  factory VaultItem.fromJson(Object? value) {
    if (value is! Map) throw const FormatException('Invalid vault item');
    String field(String name) =>
        value[name] is String ? value[name] as String : '';
    return VaultItem(
      id: field('id'),
      title: field('title'),
      username: field('username'),
      password: field('password'),
      website: field('website'),
      details: field('details'),
    );
  }

  static String newId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }
}

abstract class PrivateVaultStore {
  Future<bool> available();
  Future<List<VaultItem>> unlock();
  Future<void> save(List<VaultItem> items);
  Future<void> lock();
  Future<void> secureScreen(bool enabled);
}

class AndroidPrivateVaultStore implements PrivateVaultStore {
  const AndroidPrivateVaultStore();
  static const _channel = MethodChannel('pact/private_vault');

  @override
  Future<bool> available() async =>
      await _channel.invokeMethod<bool>('available') ?? false;

  @override
  Future<List<VaultItem>> unlock() async {
    final data = await _channel.invokeMethod<String>('unlock');
    final decoded = jsonDecode(data ?? '[]');
    if (decoded is! List) throw const FormatException('Invalid vault data');
    return decoded.map(VaultItem.fromJson).toList(growable: false);
  }

  @override
  Future<void> save(List<VaultItem> items) => _channel.invokeMethod<void>(
    'save',
    {'data': jsonEncode(items.map((item) => item.toJson()).toList())},
  );

  @override
  Future<void> lock() => _channel.invokeMethod<void>('lock');

  @override
  Future<void> secureScreen(bool enabled) =>
      _channel.invokeMethod<void>('secureScreen', {'enabled': enabled});
}
