import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// A small reward for using a feature. Stored only in a file on this device;
/// nothing is counted, tracked or sent anywhere.
enum PactAchievement {
  openedAbout('Curious reader', 'Opened About. Most people never do.'),
  readHelp('Read the manual', 'Opened Help. Rarer than a working printer.'),
  tookPhoto('Shutterbug', 'Took a photo inside PACT.'),
  namedPhoto('Name giver', 'Gave a photo a proper name.'),
  scannedText('Text whisperer', 'Pulled words out of a photo.'),
  enhancedPhoto('Glow-up', 'Enhanced, rotated or cropped a photo.'),
  emptiedBin('Emptied the Bin and meant it', 'No take-backs. Probably.'),
  madePdf('Paper pusher', 'Saved photos as a PDF.'),
  foundSecret('Seven taps', 'Found the room behind the PACT mark.'),
  foundInnerRoom('Room in a room', 'Found the room inside the room.'),
  wentSerious('Serious person', 'Turned on Serious mode. Respect.'),
  konami('Old-school', 'Entered the Konami code. Welcome back, 1986.'),
  whackChampion('Exterminator', 'Squashed 10 bugs in one round.'),
  pongPlayer('Sync champion', 'Kept a Sync Pong rally going for 10 hits.'),
  guessedCommit('Release historian', 'Matched 4 of 5 changes to a release.'),
  drankWater('Hydrated', 'Agreed to drink water. Legally binding-ish.');

  const PactAchievement(this.title, this.detail);

  final String title;
  final String detail;
}

class PactAchievements extends ChangeNotifier {
  PactAchievements._();

  /// One shared list for the app. Tests may call [resetForTest].
  static final PactAchievements instance = PactAchievements._();

  final Set<PactAchievement> _unlocked = <PactAchievement>{};
  Future<void>? _loading;
  bool persist = true;
  int _aboutVisitsToday = 0;
  String _visitDay = '';

  Set<PactAchievement> get unlocked => Set.unmodifiable(_unlocked);

  @visibleForTesting
  void resetForTest() {
    _unlocked.clear();
    _loading = null;
    _aboutVisitsToday = 0;
    _visitDay = '';
    persist = false;
  }

  Future<File?> _file() async {
    if (!persist) return null;
    try {
      final directory = await getApplicationSupportDirectory();
      return File(
        '${directory.path}${Platform.pathSeparator}achievements.json',
      );
    } catch (_) {
      return null;
    }
  }

  /// Reads earlier achievements once. Missing or damaged files start empty.
  Future<void> load() => _loading ??= () async {
    final file = await _file();
    if (file == null || !await file.exists()) return;
    try {
      final data = jsonDecode(await file.readAsString());
      // The first version stored only a list of names.
      final names = data is Map ? data['unlocked'] : data;
      if (names is List) {
        for (final name in names) {
          final match = PactAchievement.values
              .where((value) => value.name == name)
              .firstOrNull;
          if (match != null) _unlocked.add(match);
        }
      }
      if (data is Map) {
        _visitDay = data['visit_day'] is String ? data['visit_day'] : '';
        _aboutVisitsToday = data['visits'] is int ? data['visits'] : 0;
      }
      notifyListeners();
    } catch (_) {
      // A damaged file only loses fun badges, never notes.
    }
  }();

  Future<void> _save() async {
    final file = await _file();
    if (file == null) return;
    try {
      await file.parent.create(recursive: true);
      await file.writeAsString(
        jsonEncode({
          'unlocked': [for (final value in _unlocked) value.name],
          'visit_day': _visitDay,
          'visits': _aboutVisitsToday,
        }),
        flush: true,
      );
    } catch (_) {
      // Keep the badge for this session even if it cannot be saved.
    }
  }

  /// Records [achievement]. Returns true the first time.
  Future<bool> unlock(PactAchievement achievement) async {
    await load();
    if (!_unlocked.add(achievement)) return false;
    notifyListeners();
    await _save();
    return true;
  }

  /// Counts About visits for today and returns the new count (1 = first).
  Future<int> countAboutVisit(DateTime now) async {
    await load();
    final day =
        '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    if (day != _visitDay) {
      _visitDay = day;
      _aboutVisitsToday = 0;
    }
    _aboutVisitsToday++;
    await _save();
    return _aboutVisitsToday;
  }
}
