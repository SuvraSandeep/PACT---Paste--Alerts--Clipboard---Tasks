import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../settings/pact_achievements.dart';
import 'about_fun.dart';

/// A real bug that was fixed, with a short epitaph. Taken from the QA change
/// log so the jokes stay true.
class DeadBug {
  const DeadBug(this.name, this.when, this.epitaph, this.plain);

  final String name;
  final String when;
  final String epitaph;

  /// The same fact without the joke, for Serious mode.
  final String plain;
}

const deadBugs = <DeadBug>[
  DeadBug(
    'Scan document',
    'v16.2, 2026',
    'Failed every time. Cause of death: a catch block that said the same thing to everyone.',
    'The document scanner failed on the owner’s phone and its error hid the cause. It was removed in v16.3.',
  ),
  DeadBug(
    'The invisible Camera button',
    'v16.0.1, 2026',
    'Lived in a layout the app never showed. Very private. Too private.',
    'The Camera button was only in a screen layout the real app shell did not use. Fixed in v16.2.',
  ),
  DeadBug(
    'Photos that were never in Photos',
    'v16.2, 2026',
    'Only counted photos that came with a note attached. Loners were ignored.',
    'The Photos view only listed notes with attached photos. Fixed in v16.3.',
  ),
  DeadBug(
    'Empty Bin (photos edition)',
    'v16.2, 2026',
    'Emptied the notes, kept the photos. Selective hearing.',
    'Empty Bin removed notes but left photos. Fixed in v16.3.',
  ),
  DeadBug(
    'The 100-photo ceiling',
    'v16.2, 2026',
    'Photo 101 waited outside forever. Nobody told it why.',
    'The photo list stopped at 100 items. Fixed in v16.3.',
  ),
  DeadBug(
    'R8 vs optional OCR scripts',
    'v16.0.1, 2026',
    'Release build died looking for Korean it was never asked to read.',
    'The Android release build failed on missing optional text-recognition classes. Fixed with shrinker rules.',
  ),
  DeadBug(
    'Lint crash on Java 17',
    'v16.0.1, 2026',
    'Tripped over List.removeLast() and took the whole build with it.',
    'A build-tool lint step crashed on Java 17. Fixed by updating the Android Gradle plugin.',
  ),
];

/// One honest line per release.
const releaseTaglines = <(String, String, String)>[
  (
    '16.6',
    'The browser stopped dressing like a form and started dressing like PACT.',
    'PACT Web looks like the app after you connect, and clipboard text reaches the phone with a receipt.',
  ),
  (
    '16.5',
    'Every note got a name. Even the ones that did not ask for one.',
    'Note names at the top of the note, with an automatic name from the first line.',
  ),
  (
    '16.4',
    'Notes got a title, and text scanning got its constructors back.',
    'Keep-style title field and a release-build fix for Scan for text.',
  ),
  (
    '16.3',
    'The one where photos got names, and a bouncer.',
    'Photos become notes with unique names, editing tools, PDF export and photo backup.',
  ),
  (
    '16.2',
    'The Camera button finally left the witness protection program.',
    'Camera, file and scan buttons in the real app shell.',
  ),
  (
    '16.1',
    'We spelled out our own name. Took a while.',
    'Full product name in About and Settings.',
  ),
  (
    '16.0.1',
    'A patch release that exists because a build tool had feelings.',
    'Release build fixes for the Android shrinker and lint.',
  ),
  (
    '16.0',
    'Everything folds now. Folders, topics, our patience.',
    'Collapsed folders, topics and spaces; Android camera capture.',
  ),
  (
    '15.6',
    'Pairing got a tour guide and a six-character code.',
    'Easier pairing, first-run tour and Help.',
  ),
];

/// The committee that builds PACT. It has one member wearing several hats.
const committee = <(String, String, String)>[
  (
    'Suvra the product owner',
    'Writes the wish list. Then adds three more wishes.',
    'Product owner.',
  ),
  (
    'Suvra the developer',
    'Writes the code, the tests and the excuses. Has opinions about checksums.',
    'Developer: app, sync, releases and signing.',
  ),
  (
    'Suvra the tester',
    'The only member who can actually hold a phone.',
    'Tester on Android, Windows and PACT Web.',
  ),
  (
    'Suvra at 2 AM',
    'Responsible for the DO NOT PRESS button. Denies everything.',
    'Late-night maintainer.',
  ),
];

/// Things that are honestly not built, signed or tested yet.
const knownIssues = <(String, String)>[
  (
    'Windows is unsigned. SmartScreen has opinions.',
    'The Windows app is not signed, so Windows may block or warn before opening it.',
  ),
  (
    'The Microsoft Store has not met us yet.',
    'The Store submission is not certified.',
  ),
  (
    'v16.6 has not been on a real phone. It is an optimist.',
    'This version has not passed physical device tests.',
  ),
  (
    'Scan for text only speaks Android.',
    'Text scanning works only on Android.',
  ),
  (
    'Find page likes a light page on a dark table. It is picky.',
    'Automatic page detection works best with a light page on a darker surface.',
  ),
  (
    'Two network tests occasionally sulk.',
    'Two device-sync tests sometimes time out on the test machine.',
  ),
  (
    'Photos attached to notes skip the photo backup.',
    'The photo backup leaves out photos attached to notes.',
  ),
];

/// Extra About sections: stats, achievements, dead bugs, release notes,
/// contributors and known issues. In [serious] mode every line is plain.
class AboutExtras extends StatefulWidget {
  const AboutExtras({super.key, required this.serious, this.openRepository});

  final bool serious;
  final Future<ItemStore> Function()? openRepository;

  @override
  State<AboutExtras> createState() => _AboutExtrasState();
}

class _AboutExtrasState extends State<AboutExtras> {
  ({int notes, int neverEdited, int photos, int namedPhotos, int inBin})?
  _stats;

  @override
  void initState() {
    super.initState();
    PactAchievements.instance.addListener(_changed);
    PactAchievements.instance.load();
    _loadStats();
  }

  @override
  void dispose() {
    PactAchievements.instance.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  Future<void> _loadStats() async {
    final open = widget.openRepository;
    if (open == null) return;
    try {
      final store = await open();
      if (store is! LocalItemRepository) return;
      final stats = await store.aboutStats();
      if (mounted) setState(() => _stats = stats);
    } catch (_) {
      // Stats are decoration; the page works without them.
    }
  }

  Widget _section(
    ThemeData theme,
    String key,
    String title,
    List<Widget> children,
  ) => Card.outlined(
    key: Key(key),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Semantics(
            header: true,
            child: Text(title, style: theme.textTheme.titleMedium),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    ),
  );

  Widget _line(String bold, String rest, {String? plainLabel}) {
    final text = Text.rich(
      TextSpan(
        children: [
          TextSpan(
            text: bold,
            style: const TextStyle(fontWeight: FontWeight.w700),
          ),
          if (rest.isNotEmpty) TextSpan(text: ' $rest'),
        ],
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      // Screen readers hear the plain fact, never the joke.
      child: plainLabel == null
          ? text
          : Semantics(label: plainLabel, excludeSemantics: true, child: text),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final serious = widget.serious;
    final stats = _stats;
    final unlocked = PactAchievements.instance.unlocked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (stats != null)
          _section(theme, 'about-stats', serious ? 'Your data' : 'Stats', [
            Text(
              serious
                  ? '${stats.notes} notes, ${stats.photos} photos (${stats.namedPhotos} named), ${stats.inBin} items in the Recycle Bin.'
                  : 'You saved ${stats.notes} notes. ${stats.neverEdited} were never edited again. We don’t judge. We count. See your year in review for the ones never opened. '
                        '${stats.photos} photos, ${stats.namedPhotos} with real names. ${stats.inBin} things are waiting in the Bin, hoping.',
            ),
            const SizedBox(height: 4),
            Text(
              'Counted on this device just now. Private folders are left out.',
              style: theme.textTheme.bodySmall,
            ),
          ]),
        const SizedBox(height: 12),
        _section(
          theme,
          'about-achievements',
          serious
              ? 'Achievements (${unlocked.length} of ${PactAchievement.values.length})'
              : 'Achievements (${unlocked.length}/${PactAchievement.values.length}, nobody is watching)',
          [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final achievement in PactAchievement.values)
                  Tooltip(
                    message: unlocked.contains(achievement)
                        ? achievement.detail
                        : 'Not unlocked yet',
                    child: Chip(
                      key: Key('achievement-${achievement.name}'),
                      avatar: Icon(
                        unlocked.contains(achievement)
                            ? Icons.emoji_events
                            : Icons.lock_outline,
                        size: 18,
                      ),
                      label: Text(
                        unlocked.contains(achievement)
                            ? achievement.title
                            : (serious ? achievement.title : '???'),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              'Saved only in a file on this device. Nothing is tracked or sent anywhere.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
        const SizedBox(height: 12),
        _section(
          theme,
          'about-dead-bugs',
          serious ? 'Fixed bugs' : 'Museum of dead bugs',
          [
            for (final bug in deadBugs)
              _line(
                serious
                    ? '${bug.name} (${bug.when}).'
                    : '${bug.name}, ${bug.when}.',
                serious ? bug.plain : bug.epitaph,
                plainLabel: serious ? null : '${bug.name}: ${bug.plain}',
              ),
          ],
        ),
        const SizedBox(height: 12),
        _section(
          theme,
          'about-release-notes',
          serious
              ? 'Release notes'
              : 'Release notes by someone who has seen things',
          [
            for (final release in releaseTaglines)
              _line(
                '${release.$1}:',
                serious ? release.$3 : release.$2,
                plainLabel: serious
                    ? null
                    : 'Version ${release.$1}: ${release.$3}',
              ),
          ],
        ),
        const SizedBox(height: 12),
        _section(
          theme,
          'about-committee',
          serious ? 'Contributors' : 'Meet the committee',
          [
            Text(
              serious
                  ? 'PACT is designed, built and tested by Suvra Sandeep Dwibedy.'
                  : 'The committee has four members. They are all the same person. Meetings are very short.',
            ),
            const SizedBox(height: 8),
            for (final member in committee)
              serious
                  ? _line('${member.$1}:', member.$3)
                  : Tooltip(
                      message: 'Long-press for a hot take',
                      child: GestureDetector(
                        key: Key('committee-${member.$1}'),
                        onLongPress: () => ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                '${member.$1}: ${committeeHotTakes[member.$1] ?? '“No comment.”'}',
                              ),
                            ),
                          ),
                        child: _line(
                          '${member.$1}:',
                          member.$2,
                          plainLabel: '${member.$1}: ${member.$3}',
                        ),
                      ),
                    ),
          ],
        ),
        const SizedBox(height: 12),
        _section(
          theme,
          'about-known-issues',
          serious ? 'Known issues' : 'Known issues (honest edition)',
          [
            for (final issue in knownIssues)
              _line(
                '•',
                serious ? issue.$2 : issue.$1,
                plainLabel: serious ? null : issue.$2,
              ),
          ],
        ),
      ],
    );
  }
}

/// The hidden room behind seven taps on the PACT mark. Fake data only.
/// Seven more taps on the door icon open a smaller room.
class SecretRoomPage extends StatefulWidget {
  const SecretRoomPage({super.key, this.serious = false});

  final bool serious;

  @override
  State<SecretRoomPage> createState() => _SecretRoomPageState();
}

class _SecretRoomPageState extends State<SecretRoomPage> {
  int _taps = 0;

  void _tapDoor() {
    _taps++;
    if (_taps < 7) return;
    _taps = 0;
    unawaited(PactAchievements.instance.unlock(PactAchievement.foundInnerRoom));
    Navigator.push<void>(
      context,
      MaterialPageRoute(builder: (_) => InnerRoomPage(serious: widget.serious)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final serious = widget.serious;
    final lines = serious
        ? const [
            'This screen lists a few facts about how PACT is built.',
            'Notes are stored in SQLite on each device.',
            'Devices sync directly over Wi-Fi after you compare a safety code.',
            'Every change gets a change ID in the QA log.',
          ]
        : const [
            'You tapped a logo seven times. We are a little worried, but mostly flattered.',
            'Classified fact: every change here gets a CHG number and a test log entry. Even this room.',
            'Rejected feature ideas: blockchain notes, auto-generated grocery lists, a second committee.',
            'Lines of this app written after midnight: most. Lines reviewed by a linter: hopefully all.',
            'Fake data only. Your real notes are not in this room. They are not even nearby.',
          ];
    return Scaffold(
      appBar: AppBar(
        title: Text(serious ? 'Behind the scenes' : 'The room behind the mark'),
      ),
      body: ListView(
        key: const Key('secret-room'),
        padding: const EdgeInsets.all(20),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: IconButton(
              key: const Key('secret-room-door'),
              tooltip: 'Door',
              iconSize: 48,
              color: theme.colorScheme.primary,
              onPressed: _tapDoor,
              icon: const Icon(Icons.meeting_room_outlined),
            ),
          ),
          const SizedBox(height: 12),
          for (final line in lines)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(line, style: theme.textTheme.bodyLarge),
            ),
          FilledButton(
            key: const Key('secret-room-leave'),
            onPressed: () => Navigator.pop(context),
            child: Text(serious ? 'Back' : 'Leave quietly'),
          ),
        ],
      ),
    );
  }
}

class InnerRoomPage extends StatelessWidget {
  const InnerRoomPage({super.key, this.serious = false});

  final bool serious;

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(serious ? 'Inner room' : 'A smaller room')),
    body: Center(
      key: const Key('inner-room'),
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              serious
                  ? 'There is nothing else here.'
                  : 'Okay, there’s nothing here. You win.',
              style: Theme.of(context).textTheme.headlineSmall,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 16),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Back'),
            ),
          ],
        ),
      ),
    ),
  );
}
