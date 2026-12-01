import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

enum PactTheme { system, light, dark, neon, forest, sunset }

enum PactTextAlignment { left, center, right }

class AppearanceSettings {
  const AppearanceSettings({
    this.theme = PactTheme.dark,
    this.alignment = PactTextAlignment.left,
    this.isMonospace = true,
    this.wordWrap = true,
    this.showLineNumbers = true,
  });

  final PactTheme theme;
  final PactTextAlignment alignment;
  final bool isMonospace;
  final bool wordWrap;
  final bool showLineNumbers;

  AppearanceSettings copyWith({
    PactTheme? theme,
    PactTextAlignment? alignment,
    bool? isMonospace,
    bool? wordWrap,
    bool? showLineNumbers,
  }) => AppearanceSettings(
    theme: theme ?? this.theme,
    alignment: alignment ?? this.alignment,
    isMonospace: isMonospace ?? this.isMonospace,
    wordWrap: wordWrap ?? this.wordWrap,
    showLineNumbers: showLineNumbers ?? this.showLineNumbers,
  );

  Map<String, String> toJson() => {
    'theme': theme.name,
    'alignment': alignment.name,
    'isMonospace': isMonospace.toString(),
    'wordWrap': wordWrap.toString(),
    'showLineNumbers': showLineNumbers.toString(),
  };

  factory AppearanceSettings.fromJson(Map<String, dynamic> json) =>
      AppearanceSettings(
        theme: PactTheme.values.firstWhere(
          (value) => value.name == json['theme'],
          orElse: () => PactTheme.dark,
        ),
        alignment: PactTextAlignment.values.firstWhere(
          (value) => value.name == json['alignment'],
          orElse: () => PactTextAlignment.left,
        ),
        isMonospace: json['isMonospace'] != 'false',
        wordWrap: json['wordWrap'] != 'false',
        showLineNumbers: json['showLineNumbers'] != 'false',
      );
}

abstract interface class AppearanceStore {
  Future<AppearanceSettings> load();
  Future<void> save(AppearanceSettings settings);
}

class FileAppearanceStore implements AppearanceStore {
  const FileAppearanceStore();

  Future<File> _file() async {
    final directory = await getApplicationSupportDirectory();
    await directory.create(recursive: true);
    return File('${directory.path}${Platform.pathSeparator}appearance.json');
  }

  @override
  Future<AppearanceSettings> load() async {
    final file = await _file();
    if (!await file.exists()) return const AppearanceSettings();
    try {
      return AppearanceSettings.fromJson(
        jsonDecode(await file.readAsString()) as Map<String, dynamic>,
      );
    } on FormatException {
      return const AppearanceSettings();
    } on TypeError {
      return const AppearanceSettings();
    }
  }

  @override
  Future<void> save(AppearanceSettings settings) async {
    final file = await _file();
    await file.writeAsString(jsonEncode(settings.toJson()), flush: true);
  }
}

class AppearanceController extends ChangeNotifier {
  AppearanceController(this.store);

  final AppearanceStore store;
  AppearanceSettings settings = const AppearanceSettings();
  String? error;
  Future<void> _pending = Future<void>.value();
  bool _disposed = false;

  Future<void> load() {
    final task = () async {
      try {
        settings = await store.load();
        error = null;
      } catch (_) {
        error = 'Could not load appearance settings. Defaults are in use.';
      }
      if (!_disposed) notifyListeners();
    }();
    _pending = task;
    return task;
  }

  Future<void> setTheme(PactTheme theme) =>
      _enqueue((current) => current.copyWith(theme: theme));
  Future<void> setAlignment(PactTextAlignment alignment) =>
      _enqueue((current) => current.copyWith(alignment: alignment));
  Future<void> setMonospace(bool value) =>
      _enqueue((current) => current.copyWith(isMonospace: value));
  Future<void> setWordWrap(bool value) =>
      _enqueue((current) => current.copyWith(wordWrap: value));
  Future<void> setShowLineNumbers(bool value) =>
      _enqueue((current) => current.copyWith(showLineNumbers: value));

  Future<void> _enqueue(
    AppearanceSettings Function(AppearanceSettings) change,
  ) {
    final task = _pending.then((_) async {
      final next = change(settings);
      await store.save(next);
      settings = next;
      error = null;
      if (!_disposed) notifyListeners();
    });
    _pending = task.catchError((Object _) {});
    return task;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}

extension PactTextAlignmentView on PactTextAlignment {
  TextAlign get textAlign => switch (this) {
    PactTextAlignment.left => TextAlign.left,
    PactTextAlignment.center => TextAlign.center,
    PactTextAlignment.right => TextAlign.right,
  };
}
