import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

import '../data/local_item_repository.dart';

enum PactTheme { system, light, dark, neon, forest, sunset, cyberpunk }

enum PactTextAlignment { left, center, right }

/// Scripts the on-device text scanner can read. Latin is always available.
enum PactOcrScript { latin, devanagari, chinese, japanese, korean }

class AppearanceSettings {
  const AppearanceSettings({
    this.theme = PactTheme.dark,
    this.alignment = PactTextAlignment.left,
    this.isMonospace = true,
    this.wordWrap = true,
    this.showLineNumbers = true,
    this.tourSeen = false,
    this.autoScanPhotos = false,
    this.ocrScript = PactOcrScript.latin,
    this.binDays = 30,
    this.seriousMode = false,
    this.aboutSounds = false,
  });

  final PactTheme theme;
  final PactTextAlignment alignment;
  final bool isMonospace;
  final bool wordWrap;
  final bool showLineNumbers;
  final bool tourSeen;
  final bool autoScanPhotos;
  final PactOcrScript ocrScript;
  final int binDays;
  final bool seriousMode;
  final bool aboutSounds;

  AppearanceSettings copyWith({
    PactTheme? theme,
    PactTextAlignment? alignment,
    bool? isMonospace,
    bool? wordWrap,
    bool? showLineNumbers,
    bool? tourSeen,
    bool? autoScanPhotos,
    PactOcrScript? ocrScript,
    int? binDays,
    bool? seriousMode,
    bool? aboutSounds,
  }) => AppearanceSettings(
    theme: theme ?? this.theme,
    alignment: alignment ?? this.alignment,
    isMonospace: isMonospace ?? this.isMonospace,
    wordWrap: wordWrap ?? this.wordWrap,
    showLineNumbers: showLineNumbers ?? this.showLineNumbers,
    tourSeen: tourSeen ?? this.tourSeen,
    autoScanPhotos: autoScanPhotos ?? this.autoScanPhotos,
    ocrScript: ocrScript ?? this.ocrScript,
    binDays: binDays ?? this.binDays,
    seriousMode: seriousMode ?? this.seriousMode,
    aboutSounds: aboutSounds ?? this.aboutSounds,
  );

  Map<String, String> toJson() => {
    'theme': theme.name,
    'alignment': alignment.name,
    'isMonospace': isMonospace.toString(),
    'wordWrap': wordWrap.toString(),
    'showLineNumbers': showLineNumbers.toString(),
    'tourSeen': tourSeen.toString(),
    'autoScanPhotos': autoScanPhotos.toString(),
    'ocrScript': ocrScript.name,
    'binDays': binDays.toString(),
    'seriousMode': seriousMode.toString(),
    'aboutSounds': aboutSounds.toString(),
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
        tourSeen: json['tourSeen'] == 'true',
        autoScanPhotos: json['autoScanPhotos'] == 'true',
        ocrScript: PactOcrScript.values.firstWhere(
          (value) => value.name == json['ocrScript'],
          orElse: () => PactOcrScript.latin,
        ),
        binDays:
            const [
              7,
              30,
              90,
              365,
              3650,
            ].contains(int.tryParse('${json['binDays']}'))
            ? int.parse('${json['binDays']}')
            : 30,
        seriousMode: json['seriousMode'] == 'true',
        aboutSounds: json['aboutSounds'] == 'true',
      );
}

abstract interface class AppearanceStore {
  Future<AppearanceSettings> load();
  Future<void> save(AppearanceSettings settings);
}

class FileAppearanceStore implements AppearanceStore {
  const FileAppearanceStore({this.directory});

  final Directory? directory;

  Future<File> _file() async {
    final target = directory ?? await getApplicationSupportDirectory();
    await target.create(recursive: true);
    return File('${target.path}${Platform.pathSeparator}appearance.json');
  }

  @override
  Future<AppearanceSettings> load() async {
    final file = await _file();
    for (final candidate in [file, File('${file.path}.bak')]) {
      if (!await candidate.exists()) continue;
      try {
        return AppearanceSettings.fromJson(
          jsonDecode(await candidate.readAsString()) as Map<String, dynamic>,
        );
      } on FormatException {
        // An interrupted write can leave the primary file unusable.
      } on TypeError {
        // Try the previous complete version before using defaults.
      }
    }
    return const AppearanceSettings();
  }

  @override
  Future<void> save(AppearanceSettings settings) async {
    final file = await _file();
    final temporary = File('${file.path}.tmp');
    final backup = File('${file.path}.bak');
    await temporary.writeAsString(jsonEncode(settings.toJson()), flush: true);
    if (await file.exists()) {
      if (await backup.exists()) await backup.delete();
      await file.rename(backup.path);
    }
    await temporary.rename(file.path);
  }
}

class AppearanceController extends ChangeNotifier {
  AppearanceController(this.store);

  final AppearanceStore store;
  AppearanceSettings settings = const AppearanceSettings();
  String? error;
  bool loaded = false;
  Future<void> _pending = Future<void>.value();
  bool _disposed = false;

  Future<void> load() {
    final task = () async {
      try {
        settings = await store.load();
        _applyRetention();
        error = null;
      } catch (_) {
        error = 'Could not load appearance settings. Defaults are in use.';
      }
      loaded = true;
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
  Future<void> setAutoScanPhotos(bool value) =>
      _enqueue((current) => current.copyWith(autoScanPhotos: value));
  Future<void> setOcrScript(PactOcrScript value) =>
      _enqueue((current) => current.copyWith(ocrScript: value));
  Future<void> setBinDays(int value) =>
      _enqueue((current) => current.copyWith(binDays: value));
  Future<void> setSeriousMode(bool value) =>
      _enqueue((current) => current.copyWith(seriousMode: value));
  Future<void> setAboutSounds(bool value) =>
      _enqueue((current) => current.copyWith(aboutSounds: value));

  /// The Recycle Bin keeps recovery copies for the chosen number of days.
  void _applyRetention() {
    LocalItemRepository.binRetention = Duration(days: settings.binDays);
  }

  Future<void> markTourSeen() =>
      _enqueue((current) => current.copyWith(tourSeen: true));

  Future<void> _enqueue(
    AppearanceSettings Function(AppearanceSettings) change,
  ) {
    final task = _pending.then((_) async {
      final next = change(settings);
      await store.save(next);
      settings = next;
      _applyRetention();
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
