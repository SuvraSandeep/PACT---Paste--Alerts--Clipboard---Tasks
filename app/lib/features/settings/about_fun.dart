import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../settings/pact_achievements.dart';
import 'about_extras.dart';

/// Fake note titles for the games. Real notes never appear in games.
const fakeNoteTitles = <String>[
  'Groceries (fake)',
  'Totally real plan',
  'Ideas at 3 AM',
  'Wi-Fi password (not really)',
  'Birthday list',
  'Meeting notes nobody read',
  'Recipe: toast',
  'Things to sync',
];

/// Plays a short system click when the person turned sounds on.
void aboutClick(bool enabled) {
  if (enabled) unawaited(SystemSound.play(SystemSoundType.click));
}

Widget _gameCard(
  ThemeData theme,
  String key,
  String title,
  String subtitle,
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
        const SizedBox(height: 4),
        Text(subtitle, style: theme.textTheme.bodySmall),
        const SizedBox(height: 10),
        ...children,
      ],
    ),
  ),
);

// ---------------------------------------------------------------------------
// Bug Whack-a-mole

class BugWhackGame extends StatefulWidget {
  const BugWhackGame({super.key, this.sounds = false, this.random});

  final bool sounds;
  final math.Random? random;

  @override
  State<BugWhackGame> createState() => _BugWhackGameState();
}

class _BugWhackGameState extends State<BugWhackGame> {
  static const _holes = 9;
  static const _roundSeconds = 20;
  late final math.Random _rng = widget.random ?? math.Random();
  Timer? _tick;
  Timer? _clock;
  int? _hole;
  DeadBug? _bug;
  int _score = 0;
  int _left = 0;
  String _epitaph = 'Real bugs from PACT history. Squash them again.';

  bool get _running => _clock != null;

  @override
  void dispose() {
    _tick?.cancel();
    _clock?.cancel();
    super.dispose();
  }

  void _start() {
    _tick?.cancel();
    _clock?.cancel();
    setState(() {
      _score = 0;
      _left = _roundSeconds;
      _epitaph = 'Go!';
    });
    _pop();
    _tick = Timer.periodic(const Duration(milliseconds: 900), (_) => _pop());
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) _stop();
    });
  }

  void _stop() {
    _tick?.cancel();
    _clock?.cancel();
    _tick = null;
    _clock = null;
    if (!mounted) return;
    setState(() {
      _hole = null;
      _bug = null;
      _epitaph = _score >= 10
          ? 'Round over: $_score bugs. QA would like a word with you, in a good way.'
          : 'Round over: $_score bugs. They respawn in production. Try again.';
    });
    if (_score >= 10) {
      unawaited(
        PactAchievements.instance.unlock(PactAchievement.whackChampion),
      );
    }
  }

  void _pop() {
    if (!mounted) return;
    setState(() {
      var next = _rng.nextInt(_holes);
      if (next == _hole) next = (next + 1) % _holes;
      _hole = next;
      _bug = deadBugs[_rng.nextInt(deadBugs.length)];
    });
  }

  void _whack(int hole) {
    if (!_running || hole != _hole || _bug == null) return;
    aboutClick(widget.sounds);
    HapticFeedback.lightImpact();
    setState(() {
      _score++;
      _epitaph = '${_bug!.name}: ${_bug!.epitaph}';
      _hole = null;
      _bug = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _gameCard(
      theme,
      'game-bug-whack',
      'Bug Whack-a-mole',
      'The bugs from the museum, back for one last round.',
      [
        Row(
          children: [
            FilledButton(
              key: const Key('bug-whack-start'),
              onPressed: _running ? _stop : _start,
              child: Text(_running ? 'Stop' : 'Start round'),
            ),
            const SizedBox(width: 12),
            Semantics(
              liveRegion: true,
              child: Text(
                _running ? 'Score $_score · ${_left}s left' : 'Score $_score',
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: 300,
          child: GridView.count(
            crossAxisCount: 3,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [
              for (var i = 0; i < _holes; i++)
                Semantics(
                  button: true,
                  label: i == _hole && _bug != null
                      ? 'Bug ${_bug!.name} in hole ${i + 1}. Tap to squash.'
                      : 'Empty hole ${i + 1}',
                  excludeSemantics: true,
                  child: InkWell(
                    key: Key('bug-hole-$i'),
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _whack(i),
                    child: Ink(
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Center(
                        child: i == _hole && _bug != null
                            ? const Icon(Icons.bug_report, size: 36)
                            : const Icon(Icons.circle_outlined, size: 20),
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        Text(_epitaph, key: const Key('bug-whack-epitaph')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Guess the commit

/// Real lines from the QA change log and who made the change.
const commitQuiz = <(String, String, String)>[
  (
    'Set up the shared handoff file so several AIs could take turns.',
    'Antigravity',
    'CHG-0010',
  ),
  (
    'Gave notes Topic-based titles and split To-Do into its own section.',
    'Antigravity',
    'CHG-0111',
  ),
  (
    'Deployed the PACT Web relay and smoke-launched pact.exe on Windows.',
    'Antigravity',
    'CHG-0111-WEB',
  ),
  ('Put the Camera button back into the real app shell.', 'Codex', 'CHG-0118'),
  (
    'Fixed a release build that wanted Korean text classes it never used.',
    'Codex',
    'CHG-0116',
  ),
  (
    'Added the first-run tour and moved Help after Settings.',
    'Codex',
    'CHG-0114',
  ),
  (
    'Removed the Tasks section and made photos behave like notes.',
    'Claude',
    'CHG-0119',
  ),
  ('Opened a museum of dead bugs on the About page.', 'Claude', 'CHG-0120'),
  ('Reported that the Camera button had gone missing.', 'Suvra', 'CHG-0118'),
  ('Decided topic names must be unique in every folder.', 'Suvra', 'CHG-0120'),
];

const _quizAuthors = ['Codex', 'Antigravity', 'Claude', 'Suvra'];

class GuessTheCommitGame extends StatefulWidget {
  const GuessTheCommitGame({super.key, this.sounds = false, this.random});

  final bool sounds;
  final math.Random? random;

  @override
  State<GuessTheCommitGame> createState() => _GuessTheCommitGameState();
}

class _GuessTheCommitGameState extends State<GuessTheCommitGame> {
  static const _rounds = 5;
  late final math.Random _rng = widget.random ?? math.Random();
  late List<int> _order = _shuffle();
  int _round = 0;
  int _correct = 0;
  String? _feedback;

  List<int> _shuffle() => (List<int>.generate(
    commitQuiz.length,
    (i) => i,
  )..shuffle(_rng)).take(_rounds).toList();

  bool get _done => _round >= _rounds;

  void _answer(String author) {
    if (_done) return;
    final question = commitQuiz[_order[_round]];
    final right = question.$2 == author;
    aboutClick(widget.sounds);
    setState(() {
      if (right) _correct++;
      _feedback = right
          ? 'Correct: ${question.$2} (${question.$3}).'
          : 'Nope. That was ${question.$2} (${question.$3}).';
      _round++;
    });
    if (_done && _correct >= 4) {
      unawaited(
        PactAchievements.instance.unlock(PactAchievement.guessedCommit),
      );
    }
  }

  void _restart() => setState(() {
    _order = _shuffle();
    _round = 0;
    _correct = 0;
    _feedback = null;
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _gameCard(
      theme,
      'game-guess-commit',
      'Guess the commit',
      'Real changes from the change log. Who made each one?',
      [
        if (_done) ...[
          Text(
            'You got $_correct of $_rounds. '
            '${_correct >= 4 ? 'You know this project better than its documentation does.' : 'The change log is public, at least internally.'}',
          ),
          const SizedBox(height: 8),
          OutlinedButton(
            key: const Key('guess-commit-restart'),
            onPressed: _restart,
            child: const Text('Play again'),
          ),
        ] else ...[
          Text(
            'Question ${_round + 1} of $_rounds',
            style: theme.textTheme.labelLarge,
          ),
          const SizedBox(height: 4),
          Text(
            '“${commitQuiz[_order[_round]].$1}”',
            key: const Key('guess-commit-question'),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              for (final author in _quizAuthors)
                OutlinedButton(
                  key: Key('guess-commit-$author'),
                  onPressed: () => _answer(author),
                  child: Text(author),
                ),
            ],
          ),
        ],
        if (_feedback != null) ...[
          const SizedBox(height: 8),
          Semantics(liveRegion: true, child: Text(_feedback!)),
        ],
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Sync Pong

class SyncPongGame extends StatefulWidget {
  const SyncPongGame({super.key, this.sounds = false});

  final bool sounds;

  @override
  State<SyncPongGame> createState() => _SyncPongGameState();
}

class _SyncPongGameState extends State<SyncPongGame> {
  static const _paddle = 0.24;
  final FocusNode _focus = FocusNode();
  final math.Random _rng = math.Random();
  Timer? _timer;
  double _player = 0.5;
  double _phone = 0.5;
  double _bx = 0.5;
  double _by = 0.5;
  double _vx = 0.009;
  double _vy = 0.012;
  int _rally = 0;
  int _best = 0;
  String _title = fakeNoteTitles.first;
  String _status = 'Phone (top) vs Laptop (you, bottom). Keep the note alive.';

  bool get _running => _timer != null;

  @override
  void dispose() {
    _timer?.cancel();
    _focus.dispose();
    super.dispose();
  }

  void _serve() {
    _bx = 0.5;
    _by = 0.4;
    _vx = (_rng.nextBool() ? 1 : -1) * (0.006 + _rng.nextDouble() * 0.006);
    _vy = 0.012;
    _rally = 0;
    _title = fakeNoteTitles[_rng.nextInt(fakeNoteTitles.length)];
  }

  void _toggle() {
    if (_running) {
      _timer?.cancel();
      setState(() => _timer = null);
      return;
    }
    _focus.requestFocus();
    setState(() {
      _serve();
      _status = 'Syncing “$_title”…';
      _timer = Timer.periodic(const Duration(milliseconds: 16), (_) => _step());
    });
  }

  void _step() {
    if (!mounted) return;
    setState(() {
      _bx += _vx;
      _by += _vy;
      if (_bx < 0.02 || _bx > 0.98) _vx = -_vx;
      // The phone paddle follows the ball, a little lazily.
      _phone += ((_bx - _phone) * 0.08).clamp(-0.02, 0.02);
      if (_by <= 0.06 && _vy < 0) {
        if ((_bx - _phone).abs() <= _paddle / 2 + 0.02) {
          _vy = -_vy;
        } else {
          _status = 'Phone missed. Laptop wins this round. Somehow.';
          _serve();
        }
      }
      if (_by >= 0.94 && _vy > 0) {
        if ((_bx - _player).abs() <= _paddle / 2 + 0.02) {
          _vy = -_vy * 1.04;
          _vx += (_bx - _player) * 0.04;
          _rally++;
          if (_rally > _best) _best = _rally;
          aboutClick(widget.sounds);
          _status = 'Rally $_rally. “$_title” is still in sync.';
          if (_rally == 10) {
            unawaited(
              PactAchievements.instance.unlock(PactAchievement.pongPlayer),
            );
          }
        } else {
          _status = 'Verification failed. Retry sync.';
          HapticFeedback.mediumImpact();
          _serve();
        }
      }
    });
  }

  void _nudge(double delta) => setState(
    () => _player = (_player + delta).clamp(_paddle / 2, 1 - _paddle / 2),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return _gameCard(
      theme,
      'game-sync-pong',
      'Sync Pong',
      'Drag, or use the left and right arrow keys, to move your paddle.',
      [
        Row(
          children: [
            FilledButton(
              key: const Key('sync-pong-start'),
              onPressed: _toggle,
              child: Text(_running ? 'Pause' : 'Start'),
            ),
            const SizedBox(width: 12),
            Text('Best rally $_best'),
          ],
        ),
        const SizedBox(height: 8),
        Focus(
          focusNode: _focus,
          onKeyEvent: (_, event) {
            if (event is KeyUpEvent) return KeyEventResult.ignored;
            if (event.logicalKey == LogicalKeyboardKey.arrowLeft) {
              _nudge(-0.06);
              return KeyEventResult.handled;
            }
            if (event.logicalKey == LogicalKeyboardKey.arrowRight) {
              _nudge(0.06);
              return KeyEventResult.handled;
            }
            return KeyEventResult.ignored;
          },
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = math.min(constraints.maxWidth, 420.0);
              return Semantics(
                label: 'Sync Pong board. $_status',
                child: GestureDetector(
                  key: const Key('sync-pong-board'),
                  onHorizontalDragUpdate: (details) =>
                      _nudge(details.delta.dx / width),
                  child: SizedBox(
                    width: width,
                    height: 220,
                    child: CustomPaint(
                      painter: _PongPainter(
                        player: _player,
                        phone: _phone,
                        bx: _bx,
                        by: _by,
                        paddle: _paddle,
                        title: _title,
                        color: theme.colorScheme.primary,
                        surface: theme.colorScheme.surfaceContainerHighest,
                        text: theme.colorScheme.onSurface,
                      ),
                    ),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 6),
        Semantics(liveRegion: true, child: Text(_status)),
      ],
    );
  }
}

class _PongPainter extends CustomPainter {
  const _PongPainter({
    required this.player,
    required this.phone,
    required this.bx,
    required this.by,
    required this.paddle,
    required this.title,
    required this.color,
    required this.surface,
    required this.text,
  });

  final double player;
  final double phone;
  final double bx;
  final double by;
  final double paddle;
  final String title;
  final Color color;
  final Color surface;
  final Color text;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRRect(
      RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(12)),
      Paint()..color = surface,
    );
    final paint = Paint()..color = color;
    final w = size.width * paddle;
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(phone * size.width, size.height * 0.04),
          width: w,
          height: 8,
        ),
        const Radius.circular(4),
      ),
      paint,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(
          center: Offset(player * size.width, size.height * 0.96),
          width: w,
          height: 8,
        ),
        const Radius.circular(4),
      ),
      paint,
    );
    final ball = Offset(bx * size.width, by * size.height);
    canvas.drawCircle(ball, 7, paint);
    final label = TextPainter(
      text: TextSpan(
        text: title,
        style: TextStyle(color: text, fontSize: 10),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: 140);
    label.paint(canvas, ball + const Offset(10, -6));
    final labels = TextPainter(
      text: TextSpan(
        text: 'PHONE',
        style: TextStyle(color: text.withValues(alpha: 0.6), fontSize: 9),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    labels.paint(canvas, Offset(6, size.height * 0.08));
    final laptop = TextPainter(
      text: TextSpan(
        text: 'LAPTOP (YOU)',
        style: TextStyle(color: text.withValues(alpha: 0.6), fontSize: 9),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    laptop.paint(canvas, Offset(6, size.height * 0.86));
  }

  @override
  bool shouldRepaint(_PongPainter oldDelegate) => true;
}

// ---------------------------------------------------------------------------
// Year in review, Bin confessional and personality

String _personality(PactReview review) {
  if (review.photos >= 20 && review.unnamedPhotos * 2 >= review.photos) {
    return 'Photo hoarder: ${review.unnamedPhotos} photos without names. They have feelings too.';
  }
  if (review.folders >= 8) {
    return 'Folder architect: ${review.folders} folders. Each one a tiny kingdom.';
  }
  if (review.notes <= 3) {
    return 'Minimalist: ${review.notes} notes in total. Marie Kondo is taking notes.';
  }
  if (review.deleted > review.notes) {
    return 'Ruthless editor: more things deleted than kept.';
  }
  return 'Balanced archivist: notes, photos and folders in suspicious harmony.';
}

String _plainPersonality(PactReview review) {
  if (review.photos >= 20 && review.unnamedPhotos * 2 >= review.photos) {
    return 'Most of your photos have no name yet.';
  }
  if (review.folders >= 8) return 'You use many folders.';
  if (review.notes <= 3) return 'You have only a few notes.';
  if (review.deleted > review.notes) {
    return 'You have deleted more items than you keep.';
  }
  return 'Your notes, photos and folders are evenly used.';
}

String _since(DateTime? since) {
  if (since == null) return 'since this version';
  final local = since.toLocal();
  return 'since ${local.day}/${local.month}/${local.year}';
}

class YearInReviewCard extends StatefulWidget {
  const YearInReviewCard({
    super.key,
    required this.serious,
    required this.openRepository,
  });

  final bool serious;
  final Future<ItemStore> Function()? openRepository;

  @override
  State<YearInReviewCard> createState() => _YearInReviewCardState();
}

class _YearInReviewCardState extends State<YearInReviewCard> {
  PactReview? _review;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final open = widget.openRepository;
    if (open == null) return;
    try {
      final store = await open();
      if (store is! LocalItemRepository) return;
      final review = await store.reviewStats();
      if (mounted) setState(() => _review = review);
    } catch (_) {
      // Decoration only.
    }
  }

  @override
  Widget build(BuildContext context) {
    final review = _review;
    if (review == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final serious = widget.serious;
    final lines = <(String, String)>[
      (
        'Notes never opened ${_since(review.openTrackingSince)}: ${review.neverOpened}.',
        serious ? '' : 'They are waiting. Patiently. Mostly.',
      ),
      if (review.busiestDay != null)
        (
          'Busiest day: ${review.busiestDay}, ${review.busiestDayCount} notes.',
          serious ? '' : 'Something happened on ${review.busiestDay}s.',
        ),
      if (review.longestNote > 0)
        (
          'Longest note: ${review.longestNote} characters.',
          serious
              ? ''
              : review.longestNote > 3000
              ? 'A novel by PACT standards.'
              : 'Short and sweet.',
        ),
      if (review.topTopic != null)
        (
          'Most-used topic: ${review.topTopic} (${review.topTopicUses} notes).',
          serious ? '' : 'We sense a theme.',
        ),
      (
        'Bin: ${review.deleted} items deleted, ${review.restored} restored.',
        serious
            ? ''
            : review.deleted > review.restored
            ? 'The other ${review.deleted - review.restored} know what they did.'
            : 'Everyone came back. Heartwarming.',
      ),
      (serious ? _plainPersonality(review) : _personality(review), ''),
    ];
    return Card.outlined(
      key: const Key('about-year-review'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                serious ? 'Your PACT in numbers' : 'Your year in review',
                style: theme.textTheme.titleMedium,
              ),
            ),
            const SizedBox(height: 8),
            for (final (fact, joke) in lines)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Semantics(
                  label: fact,
                  excludeSemantics: true,
                  child: Text(joke.isEmpty ? fact : '$fact $joke'),
                ),
              ),
            Text(
              'Counted on this device just now. Private folders are left out, and nothing is shared.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// How this page was made, committee chat, sponsor slot and footer contract

class HowThisPageWasMade extends StatelessWidget {
  const HowThisPageWasMade({
    super.key,
    required this.version,
    this.serious = false,
  });

  final String version;
  final bool serious;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final facts = [
      'App version: $version',
      'Database schema: ${LocalItemRepository.schemaVersion}',
      'Change IDs so far: CHG-0001 to CHG-0121',
      'Numbered test cases: TC-001 to TC-110',
      'Dead bugs in the museum: ${deadBugs.length}',
    ];
    const madeUp = [
      '17 meetings were held about the DO NOT PRESS button. 0 were necessary.',
      'Coffee consumed: unmeasured, because PACT does not track you either.',
      'Times someone said "it works on my machine": classified.',
    ];
    return Card.outlined(
      key: const Key('about-how-made'),
      color: const Color(0xFF0B1020),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: DefaultTextStyle(
          style: const TextStyle(
            fontFamily: 'monospace',
            fontSize: 12,
            color: Color(0xFFB7F7C8),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Semantics(
                header: true,
                child: Text(
                  '> how_this_page_was_made --verbose',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontFamily: 'monospace',
                    color: const Color(0xFF7CF29A),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              const Text('REAL FACTS'),
              for (final fact in facts) Text('  ✓ $fact'),
              if (!serious) ...[
                const SizedBox(height: 8),
                const Text('MADE-UP COMMENTARY (clearly fake)'),
                for (final line in madeUp)
                  ExcludeSemantics(child: Text('  ~ $line')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

const _chat = <(String, String)>[
  ('Suvra', 'The About page needs to be extraordinarily fun.'),
  ('Claude', 'Proposing a museum of dead bugs. Serif font, very dignified.'),
  ('Codex', 'Serif? We have checksums older than that idea.'),
  ('Antigravity', 'Can the font float? Asking for myself.'),
  ('Suvra', 'Can it ship before the competition?'),
  (
    'Claude',
    'It can ship before the tests run. Whether it should is a different meeting.',
  ),
  ('Codex', 'Logged as CHG-0121. Test result: Not run. Honesty: Pass.'),
];

class CommitteeChat extends StatelessWidget {
  const CommitteeChat({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.outlined(
      key: const Key('about-committee-chat'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Semantics(
              header: true,
              child: Text(
                '#pact-committee',
                style: theme.textTheme.titleMedium,
              ),
            ),
            Text(
              'Dramatization. These messages were never sent.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 8),
            ExcludeSemantics(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final (who, text) in _chat)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text.rich(
                        TextSpan(
                          children: [
                            TextSpan(
                              text: '$who: ',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            TextSpan(text: text),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

const sponsorAds = <String>[
  'Tired of losing photos? Try the Recycle Bin. Your chosen number of days, no subscription.',
  'Feeling disorganized? Folders. Now with unique topic names. Order is sexy.',
  'Lost in your own notes? Search finds words inside photos too. Results may vary with handwriting.',
  'Two devices, one Wi-Fi, zero cloud bills. Restrictions: a safety code. Worth it.',
  'Too many jokes on this page? Serious mode. One switch. Total silence.',
];

class SponsorSlot extends StatefulWidget {
  const SponsorSlot({super.key, required this.autoRotate});

  final bool autoRotate;

  @override
  State<SponsorSlot> createState() => _SponsorSlotState();
}

class _SponsorSlotState extends State<SponsorSlot> {
  int _index = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.autoRotate) {
      _timer = Timer.periodic(const Duration(seconds: 8), (_) => _next());
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _next() {
    if (mounted) setState(() => _index = (_index + 1) % sponsorAds.length);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card.filled(
      key: const Key('about-sponsor'),
      child: InkWell(
        onTap: _next,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SPONSORED BY NOBODY',
                style: theme.textTheme.labelSmall?.copyWith(letterSpacing: 1.4),
              ),
              const SizedBox(height: 6),
              Text(sponsorAds[_index], key: const Key('about-sponsor-text')),
              const SizedBox(height: 4),
              Text(
                'Tap for another ad. Every ad is for PACT. We are our only client.',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class FooterContract extends StatefulWidget {
  const FooterContract({super.key, this.sounds = false});

  final bool sounds;

  @override
  State<FooterContract> createState() => _FooterContractState();
}

class _FooterContractState extends State<FooterContract> {
  bool _agreed = false;

  @override
  Widget build(BuildContext context) => Card.outlined(
    key: const Key('about-contract'),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'By scrolling this far you agree to drink a glass of water.',
          ),
          const SizedBox(height: 8),
          if (_agreed)
            const Text('Contract signed. Your kidneys thank you.')
          else
            FilledButton(
              key: const Key('about-contract-agree'),
              onPressed: () {
                aboutClick(widget.sounds);
                setState(() => _agreed = true);
                unawaited(
                  PactAchievements.instance.unlock(PactAchievement.drankWater),
                );
              },
              child: const Text('I agree'),
            ),
        ],
      ),
    ),
  );
}

// ---------------------------------------------------------------------------
// Konami code, snow and the anniversary carnival

/// Remembers the last ten directions or taps and reports the Konami code:
/// up, up, down, down, left, right, left, right, then B and A (or two taps).
class KonamiTracker {
  static const _code = ['U', 'U', 'D', 'D', 'L', 'R', 'L', 'R', 'T', 'T'];
  final List<String> _seen = [];

  /// Adds one input; returns true when the code is complete.
  bool add(String token) {
    _seen.add(token == 'B' || token == 'A' ? 'T' : token);
    if (_seen.length > _code.length) _seen.removeAt(0);
    if (_seen.length != _code.length) return false;
    for (var i = 0; i < _code.length; i++) {
      if (_seen[i] != _code[i]) return false;
    }
    _seen.clear();
    return true;
  }

  String? keyToken(LogicalKeyboardKey key) {
    if (key == LogicalKeyboardKey.arrowUp) return 'U';
    if (key == LogicalKeyboardKey.arrowDown) return 'D';
    if (key == LogicalKeyboardKey.arrowLeft) return 'L';
    if (key == LogicalKeyboardKey.arrowRight) return 'R';
    if (key == LogicalKeyboardKey.keyB) return 'B';
    if (key == LogicalKeyboardKey.keyA) return 'A';
    return null;
  }

  /// A quick pointer movement becomes a direction; a short still touch a tap.
  String? gestureToken(Offset delta, Duration elapsed) {
    if (elapsed > const Duration(milliseconds: 600)) return null;
    if (delta.distance < 12) return 'T';
    if (delta.distance < 60) return null;
    if (delta.dx.abs() > delta.dy.abs()) return delta.dx > 0 ? 'R' : 'L';
    return delta.dy > 0 ? 'D' : 'U';
  }
}

/// Falling snow for December: one slow fall when the page opens, then the
/// flakes rest. Static flakes when motion is reduced.
class SnowOverlay extends StatefulWidget {
  const SnowOverlay({super.key, required this.animate});

  final bool animate;

  @override
  State<SnowOverlay> createState() => _SnowOverlayState();
}

class _SnowOverlayState extends State<SnowOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 12),
  );
  final List<(double, double, double)> _flakes = [
    for (var i = 0; i < 40; i++)
      (
        math.Random(i).nextDouble(),
        math.Random(i * 7 + 3).nextDouble(),
        1.5 + math.Random(i * 13).nextDouble() * 2.5,
      ),
  ];

  @override
  void initState() {
    super.initState();
    if (widget.animate) _controller.forward();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, _) => CustomPaint(
          key: const Key('about-snow'),
          painter: _SnowPainter(
            _flakes,
            widget.animate ? _controller.value : 0,
          ),
          size: Size.infinite,
        ),
      ),
    ),
  );
}

class _SnowPainter extends CustomPainter {
  const _SnowPainter(this.flakes, this.t);

  final List<(double, double, double)> flakes;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xCCFFFFFF);
    for (final (x, y, r) in flakes) {
      final dy = (y + t * (0.6 + r / 6)) % 1.0;
      final dx = x + math.sin((t + y) * math.pi * 2) * 0.01;
      canvas.drawCircle(Offset(dx * size.width, dy * size.height), r, paint);
    }
  }

  @override
  bool shouldRepaint(_SnowPainter oldDelegate) => oldDelegate.t != t;
}

/// The first private commit was made on 24 November 2026.
final pactBirthday = DateTime(2026, 11, 24);

bool isPactBirthday(DateTime now) =>
    now.month == pactBirthday.month && now.day == pactBirthday.day;

int pactAge(DateTime now) => now.year - pactBirthday.year;

class BugCarnivalBanner extends StatelessWidget {
  const BugCarnivalBanner({super.key, required this.now});

  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final age = pactAge(now);
    return Card.filled(
      key: const Key('about-carnival'),
      color: const Color(0xFF3B1D5C),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Text(
          age <= 0
              ? 'Bug carnival! Today PACT got its very first commit. Every bug in the museum says hello.'
              : 'Bug carnival! PACT turns $age today. Every bug in the museum gets a party hat.',
          style: const TextStyle(color: Color(0xFFF5E1FF)),
        ),
      ),
    );
  }
}

/// Hot takes revealed by long-pressing a committee member.
const committeeHotTakes = <String, String>{
  'Suvra (the human)': '“If it is not in the change log, it did not happen.”',
  'Codex': '“Checksums are a love language.”',
  'Antigravity': '“Gravity is just a default setting.”',
  'Claude': '“Every catch block deserves its own error message.”',
};
