import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../data/local_item_repository.dart';
import '../../settings/appearance_settings.dart';
import '../../settings/pact_achievements.dart';
import 'about_extras.dart';
import 'about_fun.dart';
import 'arcade_commentary.dart';

enum _StoryMode { pain, pact }

enum _ArcadeMode { snake, laser }

enum _SnakeSpeed {
  chill(245, 'Chill'),
  classic(185, 'Classic'),
  turbo(135, 'Turbo');

  const _SnakeSpeed(this.intervalMs, this.label);
  final int intervalMs;
  final String label;
}

class AboutRealmPage extends StatefulWidget {
  const AboutRealmPage({
    super.key,
    this.appearance,
    this.openRepository,
    this.now,
  });

  /// Clock for seasonal surprises. Tests pass a fixed date.
  final DateTime Function()? now;

  /// Holds the Serious mode switch. Without it, Serious mode lasts for this
  /// visit only.
  final AppearanceController? appearance;
  final Future<ItemStore> Function()? openRepository;

  @override
  State<AboutRealmPage> createState() => _AboutRealmPageState();
}

class _AboutRealmPageState extends State<AboutRealmPage>
    with SingleTickerProviderStateMixin {
  static const List<String> _excuses = [
    'Wait, why did WhatsApp Web log me out AGAIN?',
    'Works on my laptop, must be cosmic rays hitting your router.',
    'Centered a div today, updating my bio to Principal Architect.',
    'It’s not a bug, it’s local-first suspense.',
    'Sleep is temporary. Clean architecture is forever.',
    'Pretty sure I texted that API key to myself between 40 memes last month.',
    '99 little bugs in the code, patch one down, 138 bugs around.',
    'Software designing is an art; copying snippets at 3 AM is cardio.',
    'It compiled without warnings, so I’m afraid to breathe near the keyboard.',
    'No, I didn’t ignore your ping — I was hunting a semicolon for 4 hours.',
    'Why rent a cloud server just to store 3 grocery items?',
    'My code doesn’t fail; it performs unexpected feature discoveries.',
    'Hot reload fixed it, please never ask me why.',
    'Today’s forecast: 100% chance of blaming cache invalidation.',
    'Dark mode isn’t an aesthetic choice, it protects my retinas at 2:30 AM.',
    'Every “quick 5-minute fix” is a trap laid by future regret.',
    'Almost pasted a production token into the family group. Never again.',
    'If SQLite can’t save it, honestly it wasn’t meant to survive.',
    'I wrote tests so my future self stops yelling at my past self.',
    'Everyone’s a network engineer now until the Wi-Fi drops for 4 seconds.',
    'No, I don’t want a free 7-day cloud trial with my credit card.',
    'My coffee has achieved root privileges over my nervous system.',
    'Documentation is just a love letter to whoever opens this repo next.',
    'Wi-Fi works great until two devices actually try to talk to each other.',
    'Yes, I deleted it by mistake. Thank goodness for the 30-day Recycle Bin.',
    'Real engineers read the error log before rebooting twice.',
    'If it looks silly and never loses user data, it isn’t silly.',
    'Windows Smart App Control and I are currently in couples therapy.',
    'Git blame points directly at me from 2 AM last Tuesday. Unfortunate.',
    'Clean state management is cheaper than therapy.',
    'Don’t touch that cable, localhost is currently emotionally fragile.',
    'Phone battery at 2%, still trying to scan WhatsApp Web QR code.',
    'Who needs cloud buckets when two devices share a perfectly good hotspot?',
    'Not procrastinating — just waiting for Gradle to finish indexing reality.',
    'Yes, I added an arcade inside an About screen. Call it vertical craft.',
    'Naming variables is 60% of software work; crying is the other 40%.',
    'The deadline is close enough that bugs are now reclassified as lore.',
    'Why does my laptop fan sound like a jet engine during a widget test?',
    'Someone said “just add one quick toggle” — three schemas later, here we are.',
    'Zero trackers means I genuinely have no idea what you’re typing. Good.',
    'I refactored it cleanly once. Then I needed one quick hotfix.',
    'Wait, why did I just rebuild Notepad++ inside a local notes app?',
    'My sleep schedule returns HTTP 418: I’m a teapot.',
    'That conflict copy wasn’t a glitch — both of your offline edits survived!',
    'Stop squinting at 3 AM and turn on Monospace + Gutter line numbers.',
    'Hardest problems in CS: naming, cache invalidation, and off-by-1 errors.',
    'Whenever a tutorial says “simply spin up three microservices”, run.',
    'Local-first means your notes don’t vanish when your ISP hiccups.',
    'This app uses fewer cloud servers than your toaster.',
    'Everything passes locally; CI is just there to keep me humble.',
    'If a button says DO NOT PRESS, data confirms you will still press it.',
    'Ctrl+Z cannot undo pasting a meme in the wrong chat. PACT stays local.',
    'Good UI stays calm — unless you press the forbidden red button.',
    'No forgotten passwords when everything stays right on your devices.',
    'Built with pure stubbornness and an unhealthy love for monospace fonts.',
  ];

  static const List<({int minSec, String text})> _dwellRoasts = [
    (minSec: 0, text: 'Scanning your curiosity...'),
    (minSec: 6, text: 'Wait, someone actually reads About?'),
    (minSec: 13, text: 'Your WhatsApp self-chat misses you.'),
    (minSec: 21, text: 'Software design is an art. Blink twice.'),
    (minSec: 30, text: 'Still here? Go drink water, human.'),
    (minSec: 45, text: 'Certified Spec Goblin status: Active.'),
    (minSec: 60, text: 'Still here? Settings are two taps away.'),
    (
      minSec: 120,
      text: 'Two minutes on an About page. This is now a relationship.',
    ),
  ];

  static const List<_MajorVersionInfo> _majorVersions = [
    _MajorVersionInfo(
      version: 'v16',
      title: 'Photos, names and a real note title',
      tagline: '“Every note and every photo finally answers to a name.”',
      accent: Color(0xFFF59E0B),
      items: [
        (
          '+ NOTE NAMES',
          'Each note has a name at the top, like a Keep title. It is also the note\'s topic. Leave it blank and the first line becomes the name.',
        ),
        (
          '+ WEB = APP',
          'After you connect, the browser shows the same sidebar, note cards, note names and editor as the app, shaped by the access you approved. Clipboard text sent from the browser now reports back when your device has copied it.',
        ),
        (
          '+ PHOTOS',
          'Take photo, unique photo names, Scan for text, Enhance, Rotate, Crop, Find page, PDF export and a similar-photo finder.',
        ),
        (
          '+ SAFETY NETS',
          'One encrypted backup for notes and photos, a Bin keep-time setting, and Undo for bulk and photo edits.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v15',
      title: 'Easier browser access',
      tagline: '“Choose a note, then approve exactly what the browser sees.”',
      accent: Color(0xFF84D6E7),
      items: [
        (
          '+ CAMERA TO PACT',
          'A verified Android link can open PACT directly from the browser QR; the short code remains available.',
        ),
        (
          '+ ONE NOTE OR FOLDER',
          'Open View in browser from a note, folder or topic and confirm the selected scope before sending.',
        ),
        (
          '+ SAFE SAMPLES',
          'Settings can add three labelled fake notes for a quick tour without replacing personal notes.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v14',
      title: 'PACT Web QR Sync & Scoped Sharing',
      tagline: '“View chosen notes on any computer browser — zero installs.”',
      accent: Color(0xFF84D6E7),
      items: [
        (
          '+ LIVE PACT WEB',
          'Scan the QR or enter a 6-character code at pact-web-preview.suvra-stg.workers.dev to read chosen folders, topics, or notes in any browser.',
        ),
        (
          '+ 12-DIGIT SAFETY CODE',
          'Both screens match a 12-digit confirmation code before your phone sends encrypted notes over the Cloudflare relay.',
        ),
        (
          'PRIVACY-BY-DEFAULT',
          'Read-only browser access with optional Copy toggle; The Recycle Bin, locked private folders, and photo files never leave this device.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v13',
      title: 'Private Vault (Android preview)',
      tagline: '“A separate locked place for private details on this phone.”',
      accent: Color(0xFF80CBC4),
      items: [
        (
          '+ PHONE UNLOCK',
          'Use a strong fingerprint or the phone screen lock before opening the Vault on Android 11+.',
        ),
        (
          '+ LOCAL ENCRYPTION',
          'Private items stay separate from Notes, sync, backup and Bin. The Vault locks when you leave it.',
        ),
        (
          'PREVIEW LIMIT',
          'No vault recovery or sync yet. Uninstalling or losing this phone loses these items. Use fake data for testing.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v12',
      title: 'Photos & Open Files',
      tagline: '“Keep photos beside your notes on your own devices.”',
      accent: Color(0xFF80CBC4),
      items: [
        (
          '+ PHOTOS',
          'Import JPEG, PNG or WebP photos from Open files. Tap Sync to transfer them to a paired own device on the same Wi-Fi.',
        ),
        (
          '+ TEXT FILES',
          'Android can offer PACT for .txt files. Opening creates an editable copy; it never changes the original file.',
        ),
        (
          'PREVIEW LIMIT',
          'Videos, photo backup, browser sync and photo sharing with other people are not included. The Bin is local only.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v11',
      title: 'Folders & Topics',
      tagline: '“Give every note a home and find it your way.”',
      accent: Color(0xFF80CBC4),
      items: [
        (
          '+ FOLDERS',
          'Keep each note in one folder. Existing notes stay in Inbox, and deleting a folder moves its notes back to Inbox.',
        ),
        (
          '+ TOPICS',
          'Tag notes across folders. Organize from the note menu or editor; deleting a topic never deletes its notes.',
        ),
        (
          'PREVIEW LIMIT',
          'Web QR sessions and large-file transfer are still planned. The local Bin does not sync.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v10',
      title: 'Selected Notes for People',
      tagline:
          '“Choose one note, confirm the person, and keep access visible.”',
      accent: Color(0xFFB39DDB),
      items: [
        (
          '+ PEOPLE',
          'Pair a person separately from your own devices. Only a note you choose can be offered, and the recipient must accept it.',
        ),
        (
          '+ ACCESS',
          'Review active note grants, stop future delivery, and check one accepted copy while both apps are open. Existing copies cannot be erased remotely.',
        ),
        (
          'PREVIEW LIMIT',
          'Received notes are stored as ordinary local text, not a secure credential vault. Use fake notes for this preview.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v9',
      title: 'Phone-to-Phone Pairing & Note Sync',
      tagline: '“Bring your notes together across nearby devices.”',
      accent: Color(0xFF80DEEA),
      items: [
        (
          '+ PAIR',
          'Either device can invite or join on the same Wi-Fi or hotspot. Compare the 12-digit code and approve on both devices. Camera QR capture is still planned.',
        ),
        (
          '+ SYNC',
          'Either paired device can sync and verify active text notes. The device-local Recycle Bin does not sync.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v8',
      title: 'Local Tasks & Mobile Arcade Polish',
      tagline: '“Turn a note into a next step—and play Snake without throwing your phone.”',
      accent: Color(0xFF81C784),
      items: [
        (
          '+ TASKS',
          'Create, edit, complete, and restore local tasks, or convert any note with Make task (schema v7). The Tasks section was removed in v16.3.',
        ),
        (
          '+ ARCADE',
          '320+ score-tiered commentary lines plus mobile-tuned Cyber Snake: Chill / Classic / Turbo speeds, 14x10 narrow grid, 2-step turn buffer, tap-to-steer & instant swipe.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v7',
      title: 'Encrypted Notes Backup & Multi-LAN Scan',
      tagline: '“Your notes deserve a way home—across every subnet.”',
      accent: Color(0xFF34D399),
      items: [
        (
          '+ BACKUP',
          'Manual Argon2id/AES-GCM passphrase-encrypted backup and safe idempotent merge restore for notes and local Bin copies. Device trust stays unimported.',
        ),
        (
          '+ LAN',
          'Automatic private /24 discovery deduplicates up to four active Wi-Fi/hotspot interfaces and handles explicit remote Disconnect cleanly.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v6',
      title: 'Dual-Device Views, Notepad++ Pro Tools & About Realm',
      tagline: '“Read-only peer snapshots, full markdown/diff superpowers, and an arcade inside Settings.”',
      accent: Color(0xFF00E5FF),
      items: [
        (
          '+ VIEWS',
          'Notes splits cleanly into editable This device and dated read-only Connected device views powered by SQLite v5 peer snapshots.',
        ),
        (
          '+ EDITOR',
          'Optional Notepad++ Mobile suite: Markdown Live Preview with clickable tasks, Case & Line Tools, Normal + Regex [ .* ] search, Multi-Tab switcher, and Note Diff & Compare.',
        ),
        (
          '+ UX',
          'Consistent Move to Bin and long-press / right-click menus in list and grid layouts, plus About Realm.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v5',
      title: 'Monolith UI, Themes & Notepad++ Mobile',
      tagline: '“Look at me. I am the pocket IDE now.”',
      accent: Color(0xFF38BDF8),
      items: [
        (
          '+ UI',
          'Docked Floating Capture Capsule (Paste, New Note, Checklist), Monolith color-blade cards, #code/#todo previews, and Radar Mesh Sync Hub.',
        ),
        (
          '+ EDIT',
          'Keyboard accessory bar (Undo/Redo, Tab, brackets, quotes), live stats, Monospace & Word-Wrap toggles, Find & Replace highlights, and Gutter Line Numbers.',
        ),
        (
          '+ DATA',
          'Six local themes, text alignment, UTF-8 .txt open/save copies, and recoverable offline conflict preservation (EC-10).',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v4',
      title: 'Device-Local Recycle Bin & Recovery',
      tagline: '“For deleting vital notes at 2:47 AM.”',
      accent: Color(0xFFFB7185),
      items: [
        (
          '+ BIN',
          '30-day device-local Recycle Bin with 1-tap Undo, Restore, Restore all, Delete forever, and Empty Bin.',
        ),
        (
          '+ SYNC',
          'Bin copies stay private to the device while confirmed deletions propagate cleanly via tombstones.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v3',
      title: 'Note Cards, Full Editor & Verified Sync',
      tagline: '“Trust, but verify the note inventory digest.”',
      accent: Color(0xFFF59E0B),
      items: [
        (
          '+ UX',
          'Responsive cards, full-window editor with unsaved discard confirmation, and explicit peer Disconnect.',
        ),
        (
          '+ VERIFY',
          'Authenticated inventory count + digest check confirming Phone and Laptop match.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v2',
      title: 'Cryptographic Noise Pairing & Journal Sync',
      tagline: '“Two devices whispering encrypted secrets over Wi-Fi.”',
      accent: Color(0xFFA855F7),
      items: [
        (
          '+ SEC',
          'Noise/libp2p direct LAN transport, Ed25519 peer identities, and 12-digit approval codes.',
        ),
        (
          '+ LOG',
          'Immutable SQLite operation journal and idempotent receive cursors with zero duplicates.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v1',
      title: 'Offline SQLite Inbox & Stable Signing',
      tagline: '“Local storage that outlives flaky Wi-Fi.”',
      accent: Color(0xFF34D399),
      items: [
        (
          '+ DB',
          'SQLite Inbox persistence, instant search, pinning, and restart durability.',
        ),
        (
          '+ APK',
          'Pinned release keystore enabling in-place Android upgrades while keeping existing notes.',
        ),
      ],
    ),
    _MajorVersionInfo(
      version: 'v0',
      title: 'Genesis Shell & LAN Discovery Proof',
      tagline: '“Born out of spite toward WhatsApp QR codes.”',
      accent: Color(0xFF94A3B8),
      items: [
        (
          '+ CORE',
          'Adaptive Android & Windows Flutter shell and locked The Monolith Accord (#05) identity.',
        ),
        (
          '+ LAN',
          'Outbound Wi-Fi/hotspot socket reachability, automatic /24 scan, and 6-digit connection codes.',
        ),
      ],
    ),
  ];

  final math.Random _rng = math.Random();
  late final AnimationController _chaosController = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 160),
  );
  Timer? _dwellTimer;
  Timer? _achievementTimer;

  int _dwellSeconds = 0;
  int _coreTaps = 0;
  bool _truthLogOpen = false;
  bool _chaosMode = false;
  int _excuseIndex = 0;
  _StoryMode _storyMode = _StoryMode.pain;
  String? _activeAchievement;
  final Set<String> _unlockedAchievements = <String>{};
  final Set<String> _expandedVersions = {'v16'};
  bool _localSerious = false;
  bool _localSounds = false;
  int _forbiddenPresses = 0;
  bool _flipped = false;
  bool _retro = false;
  String? _narrator;
  Orientation? _orientation;
  int? _pointerId;
  Offset _pointerStart = Offset.zero;
  DateTime _pointerAt = DateTime.now();
  final KonamiTracker _konami = KonamiTracker();
  final FocusNode _pageFocus = FocusNode();

  static const _appVersion = '16.6.0';

  DateTime get _today => widget.now?.call() ?? DateTime.now();

  bool get _sounds => widget.appearance?.settings.aboutSounds ?? _localSounds;

  Future<void> _setSounds(bool value) async {
    final appearance = widget.appearance;
    if (appearance == null) {
      setState(() => _localSounds = value);
      return;
    }
    try {
      await appearance.setAboutSounds(value);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _localSounds = value);
    }
    aboutClick(value);
  }

  void _say(String line) {
    if (_serious || !mounted || _narrator == line) return;
    setState(() => _narrator = line);
  }

  Future<void> _greetVisit() async {
    final visits = await PactAchievements.instance.countAboutVisit(_today);
    if (visits >= 2) {
      _say(
        visits == 2
            ? 'Back already? We should talk.'
            : 'Visit number $visits today. The About page is flattered and slightly concerned.',
      );
    }
  }

  bool _onScroll(ScrollNotification notification) {
    if (notification is ScrollUpdateNotification &&
        (notification.scrollDelta ?? 0).abs() > 90) {
      _say('Speed-reading the About page. Bold.');
    }
    return false;
  }

  void _onPointerDown(PointerDownEvent event) {
    _pointerId = event.pointer;
    _pointerStart = event.position;
    _pointerAt = DateTime.now();
  }

  void _onPointerUp(PointerUpEvent event) {
    if (_serious || event.pointer != _pointerId) return;
    final token = _konami.gestureToken(
      event.position - _pointerStart,
      DateTime.now().difference(_pointerAt),
    );
    if (token != null && _konami.add(token)) _toggleRetro();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    if (_serious || event is! KeyDownEvent) return KeyEventResult.ignored;
    final token = _konami.keyToken(event.logicalKey);
    if (token != null && _konami.add(token)) _toggleRetro();
    return KeyEventResult.ignored;
  }

  void _toggleRetro() {
    final next = !_retro;
    setState(() => _retro = next);
    aboutClick(_sounds);
    if (next) {
      unawaited(PactAchievements.instance.unlock(PactAchievement.konami));
      _showToast(
        'Konami code accepted. Welcome to 1986. Enter it again to leave.',
      );
    } else {
      _showToast('Back to the present. Your notes never left.');
    }
  }

  /// The forbidden button escalates: shake, then flip, then a fake countdown.
  Future<void> _pressForbidden(BuildContext context) async {
    if (_chaosMode) {
      _toggleChaosMode(context);
      return;
    }
    _forbiddenPresses++;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (_forbiddenPresses == 1) {
      _toggleChaosMode(context);
      return;
    }
    if (_forbiddenPresses == 2) {
      _showToast('Pressed it AGAIN? Fine. Have the world upside down.');
      if (!reducedMotion) {
        setState(() => _flipped = true);
        await Future<void>.delayed(const Duration(seconds: 3));
        if (mounted) setState(() => _flipped = false);
      }
      return;
    }
    _forbiddenPresses = 0;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => const _SelfDestructDialog(),
    );
  }

  bool get _serious => widget.appearance?.settings.seriousMode ?? _localSerious;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final orientation = MediaQuery.orientationOf(context);
    if (_orientation != null && orientation != _orientation && !_serious) {
      // A rebuild follows this call, so no setState is needed here.
      _narrator = orientation == Orientation.landscape
          ? 'Ah, landscape. A person of culture.'
          : 'Portrait again. Back to business.';
    }
    _orientation = orientation;
  }

  Future<void> _setSerious(bool value) async {
    if (value) {
      unawaited(PactAchievements.instance.unlock(PactAchievement.wentSerious));
    }
    if (value && _chaosMode) _toggleChaosMode(context);
    if (value) {
      _retro = false;
      _narrator = null;
    }
    final appearance = widget.appearance;
    if (appearance == null) {
      setState(() => _localSerious = value);
      return;
    }
    try {
      await appearance.setSeriousMode(value);
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) setState(() => _localSerious = value);
    }
  }

  @override
  void initState() {
    super.initState();
    unawaited(PactAchievements.instance.unlock(PactAchievement.openedAbout));
    unawaited(_greetVisit());
    _dwellTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _dwellSeconds++);
      if (_dwellSeconds == 180) {
        _say('I’ve been up since the last build. Give me a second.');
      }
    });
  }

  @override
  void dispose() {
    _dwellTimer?.cancel();
    _achievementTimer?.cancel();
    _chaosController.dispose();
    _pageFocus.dispose();
    super.dispose();
  }

  String get _currentDwellRoast {
    var msg = _dwellRoasts.first.text;
    for (final entry in _dwellRoasts) {
      if (_dwellSeconds >= entry.minSec) msg = entry.text;
    }
    return msg;
  }

  void _unlockAchievement(String text) {
    if (_unlockedAchievements.contains(text)) return;
    _unlockedAchievements.add(text);
    _achievementTimer?.cancel();
    setState(() => _activeAchievement = text);
    _achievementTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) setState(() => _activeAchievement = null);
    });
  }

  void _tapMonolithCore() {
    setState(() {
      _coreTaps++;
    });
    if (_coreTaps >= 7) {
      setState(() {
        _truthLogOpen = true;
        _coreTaps = 0;
      });
      _unlockAchievement(
        '7-TAP HACKER: Unlocked the secret Truth Log instead of sleeping.',
      );
      unawaited(PactAchievements.instance.unlock(PactAchievement.foundSecret));
      // A tap-count toast would otherwise cover the room's Leave button.
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      unawaited(
        Navigator.push<void>(
          context,
          MaterialPageRoute(builder: (_) => SecretRoomPage(serious: _serious)),
        ),
      );
    } else if (_serious) {
      return;
    } else {
      final left = 7 - _coreTaps;
      _showToast(
        'Monolith Core resonant ($left more tap${left == 1 ? '' : 's'})',
      );
    }
  }

  void _toggleChaosMode(BuildContext context) {
    final next = !_chaosMode;
    setState(() => _chaosMode = next);
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    if (next && !reducedMotion) {
      _chaosController.repeat(reverse: true);
    } else {
      _chaosController.stop();
      _chaosController.value = 0;
    }
    if (next) {
      _unlockAchievement(
        'IMPULSE CONTROL 0/10: Pressed the big red forbidden button.',
      );
      _showToast('TOLD YOU NOT TO PRESS IT! Hold onto your screen.');
    } else {
      _showToast('Crisis averted. SQLite notes untouched.');
    }
  }

  void _rollExcuse() {
    var next = _excuseIndex;
    while (next == _excuseIndex) {
      next = _rng.nextInt(_excuses.length);
    }
    setState(() => _excuseIndex = next);
    if (_excuseIndex == 50) {
      _unlockAchievement('EXCUSE CONNOISSEUR: Discovered excuse #51!');
    }
  }

  Future<void> _copyText(String value, String toast) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) _showToast(toast);
  }

  void _showToast(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  void _toggleAllVersions() {
    setState(() {
      if (_expandedVersions.length == _majorVersions.length) {
        _expandedVersions.clear();
      } else {
        _expandedVersions.addAll(_majorVersions.map((v) => v.version));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final primary = theme.colorScheme.primary;
    final chaosBorder = const Color(0xFFFF2A85);

    return Scaffold(
      appBar: AppBar(
        title: const Text(
          'About PACT',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: Center(
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: primary.withValues(alpha: 0.45)),
                ),
                child: Text(
                  'REALM_04',
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: primary,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
      body: _wrapBody(
        context,
        AnimatedBuilder(
          animation: _chaosController,
          builder: (context, child) {
            final shakeVal = _chaosMode ? _chaosController.value : 0.0;
            final dx = _chaosMode
                ? math.sin(shakeVal * math.pi * 2) * 3.5
                : 0.0;
            final dy = _chaosMode
                ? math.cos(shakeVal * math.pi * 3) * 2.5
                : 0.0;
            final tired =
                !_serious &&
                _dwellSeconds >= 180 &&
                !MediaQuery.disableAnimationsOf(context);
            return Transform.rotate(
              angle: (_flipped ? math.pi : 0) + (tired ? 0.008 : 0),
              child: Transform.translate(offset: Offset(dx, dy), child: child),
            );
          },
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1040),
              child: ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _buildSeriousSwitch(theme),
                  const SizedBox(height: 12),
                  if (_serious) ...[
                    _buildTopCyberHeader(theme, isDark, primary, chaosBorder),
                    const SizedBox(height: 16),
                    YearInReviewCard(
                      serious: true,
                      openRepository: widget.openRepository,
                    ),
                    const SizedBox(height: 12),
                    AboutExtras(
                      serious: true,
                      openRepository: widget.openRepository,
                    ),
                    const SizedBox(height: 12),
                    const HowThisPageWasMade(
                      version: _appVersion,
                      serious: true,
                    ),
                    const SizedBox(height: 16),
                  ] else ...[
                    _buildNarrator(theme),
                    if (isPactBirthday(_today)) ...[
                      BugCarnivalBanner(now: _today),
                      const SizedBox(height: 12),
                    ],
                    if (_chaosMode)
                      Container(
                        key: const Key('chaos-warning-banner'),
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: const Color(0xFF3B0719),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: chaosBorder, width: 2),
                        ),
                        child: Wrap(
                          alignment: WrapAlignment.spaceBetween,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 12,
                          runSpacing: 10,
                          children: [
                            const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.warning_amber_rounded,
                                  color: Color(0xFFFDA4AF),
                                ),
                                SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    'EARTHQUAKE TRIGGERED — I LITERALLY SAID “DO NOT PRESS”. YOUR SQLITE NOTES ARE SAFE.',
                                    style: TextStyle(
                                      fontFamily: 'monospace',
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFFFFE4E6),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            FilledButton(
                              onPressed: () =>
                                  unawaited(_pressForbidden(context)),
                              style: FilledButton.styleFrom(
                                backgroundColor: Colors.white,
                                foregroundColor: Colors.black,
                              ),
                              child: const Text(
                                'STOP SHAKING',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),

                    _buildTopCyberHeader(theme, isDark, primary, chaosBorder),
                    const SizedBox(height: 16),

                    if (_truthLogOpen) ...[
                      _buildTruthLogBanner(theme),
                      const SizedBox(height: 16),
                    ],

                    if (_activeAchievement != null) ...[
                      Container(
                        key: const Key('realm-achievement-banner'),
                        margin: const EdgeInsets.only(bottom: 14),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B)
                              .withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: const Color(0xFFF59E0B)
                                .withValues(alpha: 0.5),
                          ),
                        ),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.emoji_events_outlined,
                              color: Color(0xFFFBBF24),
                              size: 18,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _activeAchievement!,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12,
                                  color: Color(0xFFFDE68A),
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],

                    LayoutBuilder(
                      builder: (context, constraints) {
                        if (constraints.maxWidth >= 820) {
                          return Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                flex: 7,
                                child: _buildDossierCard(
                                  theme,
                                  isDark,
                                  chaosBorder,
                                ),
                              ),
                              const SizedBox(width: 16),
                              Expanded(
                                flex: 5,
                                child: _buildWhatsappCard(
                                  theme,
                                  isDark,
                                  chaosBorder,
                                ),
                              ),
                            ],
                          );
                        }
                        return Column(
                          children: [
                            _buildDossierCard(theme, isDark, chaosBorder),
                            const SizedBox(height: 16),
                            _buildWhatsappCard(theme, isDark, chaosBorder),
                          ],
                        );
                      },
                    ),
                    const SizedBox(height: 16),

                    YearInReviewCard(
                      serious: false,
                      openRepository: widget.openRepository,
                    ),
                    const SizedBox(height: 12),
                    AboutExtras(
                      serious: false,
                      openRepository: widget.openRepository,
                    ),
                    const SizedBox(height: 12),
                    SponsorSlot(
                      autoRotate: !MediaQuery.disableAnimationsOf(context),
                    ),
                    const SizedBox(height: 12),
                    const CommitteeChat(),
                    const SizedBox(height: 12),
                    const HowThisPageWasMade(version: _appVersion),
                    const SizedBox(height: 16),
                    _buildSoundSwitch(),
                    const SizedBox(height: 12),

                    _ArcadeRealmSection(
                      onAchievement: _unlockAchievement,
                      chaosMode: _chaosMode,
                      sounds: _sounds,
                    ),
                    const SizedBox(height: 16),
                    BugWhackGame(sounds: _sounds),
                    const SizedBox(height: 12),
                    GuessTheCommitGame(sounds: _sounds),
                    const SizedBox(height: 12),
                    SyncPongGame(sounds: _sounds),
                    const SizedBox(height: 16),

                    _buildVersionArchive(theme, isDark, primary, chaosBorder),
                    const SizedBox(height: 20),

                    Text(
                      'End of About Realm. Now go write an actual note before your brain drops it.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 12),
                    FooterContract(sounds: _sounds),
                    const SizedBox(height: 16),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Keyboard and gesture listeners for the Konami code, the retro theme,
  /// and the scroll-speed narrator.
  Widget _wrapBody(BuildContext context, Widget content) {
    Widget body = NotificationListener<ScrollNotification>(
      onNotification: _onScroll,
      child: content,
    );
    if (_retro) {
      final base = Theme.of(context);
      const green = Color(0xFF33FF66);
      body = Theme(
        data: base.copyWith(
          scaffoldBackgroundColor: Colors.black,
          cardTheme: base.cardTheme.copyWith(color: const Color(0xFF020A02)),
          colorScheme: base.colorScheme.copyWith(
            primary: green,
            onSurface: green,
            onSurfaceVariant: const Color(0xFF1FCC4D),
            surface: Colors.black,
            surfaceContainerHighest: const Color(0xFF052A0C),
          ),
          textTheme: base.textTheme.apply(
            fontFamily: 'monospace',
            bodyColor: green,
            displayColor: green,
          ),
        ),
        child: ColoredBox(
          key: const Key('about-retro'),
          color: Colors.black,
          child: DefaultTextStyle.merge(
            style: const TextStyle(fontFamily: 'monospace', color: green),
            child: body,
          ),
        ),
      );
    }
    return Focus(
      focusNode: _pageFocus,
      autofocus: true,
      onKeyEvent: _onKey,
      child: Listener(
        onPointerDown: _onPointerDown,
        onPointerUp: _onPointerUp,
        child: body,
      ),
    );
  }

  Widget _buildNarrator(ThemeData theme) {
    final line = _narrator;
    if (line == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: ExcludeSemantics(
        child: Text(
          '🎙 $line',
          key: const Key('about-narrator'),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontStyle: FontStyle.italic,
          ),
        ),
      ),
    );
  }

  Widget _buildSoundSwitch() => Card.outlined(
    child: SwitchListTile(
      key: const Key('about-sounds'),
      secondary: const Icon(Icons.volume_up_outlined),
      title: const Text('Sounds on this page'),
      subtitle: const Text(
        'Small clicks for games and badges. Off by default.',
      ),
      value: _sounds,
      onChanged: (value) => unawaited(_setSounds(value)),
    ),
  );

  Widget _buildSeriousSwitch(ThemeData theme) => Card.outlined(
    child: SwitchListTile(
      key: const Key('about-serious-mode'),
      secondary: const Icon(Icons.sentiment_neutral_outlined),
      title: const Text('Serious mode'),
      subtitle: Text(
        _serious
            ? 'Plain facts only. Turn off to bring the jokes back.'
            : 'Turns off the jokes, games and animations on this page.',
      ),
      value: _serious,
      onChanged: (value) => unawaited(_setSerious(value)),
    ),
  );

  Widget _buildTopCyberHeader(
    ThemeData theme,
    bool isDark,
    Color primary,
    Color chaosBorder,
  ) {
    return Card.outlined(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: _chaosMode ? chaosBorder : primary.withValues(alpha: 0.3),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final wide = constraints.maxWidth >= 620;
            final identity = Row(
              children: [
                GestureDetector(
                  key: const Key('about-monolith-core'),
                  onTap: _tapMonolithCore,
                  child: Container(
                    width: 52,
                    height: 52,
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: const Color(0xFF05080F),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: primary.withValues(alpha: 0.5)),
                    ),
                    child: CustomPaint(painter: _RealmMonolithPainter()),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 8,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            'PACT // REALM_04',
                            style: theme.textTheme.titleLarge?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                          _monoChip('0% CLOUD', const Color(0xFF34D399)),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'Personal Archive & Collaboration Tool',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        _serious
                            ? 'Version 16.6. Local-first notes and photos for Android and Windows.'
                            : 'Welcome to About. You’re one of ~4 humans who ever click this.',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );

            final controls = Wrap(
              spacing: 10,
              runSpacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: isDark
                        ? const Color(0xFF070B14)
                        : const Color(0xFFF1F5F9),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(
                      color: theme.colorScheme.outlineVariant.withValues(
                        alpha: 0.35,
                      ),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'DWELL: ${_dwellSeconds.toString().padLeft(2, '0')}s',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: primary,
                        ),
                      ),
                      Text(
                        _currentDwellRoast,
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          color: Color(0xFFFBBF24),
                        ),
                      ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  key: const Key('do-not-press-btn'),
                  onPressed: () => unawaited(_pressForbidden(context)),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFFFB7185),
                    side: BorderSide(
                      color: const Color(0xFFFB7185).withValues(alpha: 0.7),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 12,
                    ),
                  ),
                  icon: const Icon(Icons.warning_amber_rounded, size: 17),
                  label: Text(
                    _chaosMode ? 'STOP SHAKING' : 'DO NOT PRESS',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ),
              ],
            );

            if (_serious) return identity;
            if (wide) {
              return Row(
                children: [
                  Expanded(child: identity),
                  const SizedBox(width: 16),
                  controls,
                ],
              );
            }
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [identity, const SizedBox(height: 12), controls],
            );
          },
        ),
      ),
    );
  }

  Widget _buildTruthLogBanner(ThemeData theme) {
    return Container(
      key: const Key('truth-log-banner'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF1A092B),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: const Color(0xFFE879F9).withValues(alpha: 0.7),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Flexible(
                child: _monoChip('7-TAP // TRUTH LOG', const Color(0xFFE879F9)),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Close truth log',
                onPressed: () => setState(() => _truthLogOpen = false),
                icon: const Icon(Icons.close, size: 18),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            '> No trackers, no ad SDKs, no cloud login wall. You shouldn’t have to pay cloud rent just to pass 3 lines of text from your phone to your laptop.',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              color: Color(0xFFF5D0FE),
              height: 1.45,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildDossierCard(ThemeData theme, bool isDark, Color chaosBorder) {
    final boxBg = isDark ? const Color(0xFF070B14) : const Color(0xFFF1F5F9);
    final boxBorder = theme.colorScheme.outlineVariant.withValues(alpha: 0.35);

    return Card.outlined(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: _chaosMode ? chaosBorder : boxBorder),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              width: 4,
              decoration: const BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Color(0xFF38BDF8),
                    Color(0xFFF59E0B),
                    Color(0xFF34D399),
                  ],
                ),
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Text(
                                '// CREATOR_DOSSIER',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF38BDF8),
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Suvra Sandeep Dwibedy',
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Wrap(
                                spacing: 6,
                                runSpacing: 6,
                                children: [
                                  _monoChip(
                                    'ENGINEER',
                                    const Color(0xFFF59E0B),
                                  ),
                                  _monoChip(
                                    '127.0.0.1',
                                    const Color(0xFF94A3B8),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: boxBg,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(color: boxBorder),
                          ),
                          child: const Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                'SLEEP: 404',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFFB7185),
                                ),
                              ),
                              Text(
                                'COFFEE: CRIT',
                                style: TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFFFBBF24),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: boxBg,
                        borderRadius: BorderRadius.circular(12),
                        border: const Border(
                          left: BorderSide(color: Color(0xFF38BDF8), width: 3),
                        ),
                      ),
                      child: const Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '> CRAFT_MANIFESTO:',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: Color(0xFF38BDF8),
                            ),
                          ),
                          SizedBox(height: 4),
                          Text(
                            '“Today everyone copies two tutorials and calls themselves a Software Engineer — while real software designing is an art. Balancing offline conflicts, local encryption, and calm UX takes craft, not buzzwords.”',
                            style: TextStyle(fontSize: 13, height: 1.45),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        _quirkBox(
                          'DEBUG WEAPON',
                          'Breakpoints + Spite',
                          const Color(0xFF38BDF8),
                          boxBg,
                          boxBorder,
                        ),
                        _quirkBox(
                          'CLOUD SERVERS',
                          '0 (Zero Rent)',
                          const Color(0xFF34D399),
                          boxBg,
                          boxBorder,
                        ),
                        _quirkBox(
                          'CREDO',
                          'Craft > Clutter',
                          const Color(0xFFF59E0B),
                          boxBg,
                          boxBorder,
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: boxBg,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: boxBorder),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  'DEV EXCUSE GENERATOR',
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontFamily: 'monospace',
                                    fontSize: 11,
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              Text(
                                '#${(_excuseIndex + 1).toString().padLeft(2, '0')} / ${_excuses.length}',
                                key: const Key('excuse-counter'),
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF38BDF8),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '“${_excuses[_excuseIndex]}”',
                            key: const Key('dev-excuse-text'),
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Align(
                            alignment: Alignment.centerRight,
                            child: OutlinedButton.icon(
                              key: const Key('roll-excuse-btn'),
                              onPressed: _rollExcuse,
                              icon: const Icon(Icons.casino_outlined, size: 16),
                              label: const Text('New Excuse'),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 12),
                    Divider(height: 1, color: boxBorder),
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        OutlinedButton.icon(
                          key: const Key('copy-email-btn'),
                          onPressed: () => _copyText(
                            'suvra.stg@gmail.com',
                            'Copied suvra.stg@gmail.com',
                          ),
                          icon: const Icon(Icons.mail_outline, size: 16),
                          label: const Text('suvra.stg@gmail.com'),
                        ),
                        OutlinedButton.icon(
                          key: const Key('copy-linkedin-btn'),
                          onPressed: () => _copyText(
                            'https://www.linkedin.com/in/suvra13',
                            'Copied LinkedIn URL: linkedin.com/in/suvra13',
                          ),
                          icon: const Icon(Icons.work_outline, size: 16),
                          label: const Text('LinkedIn'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Text(
                      '© 2026 Suvra Sandeep Dwibedy · Local-first Android & Windows software · Zero clouds, zero trackers.',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildWhatsappCard(ThemeData theme, bool isDark, Color chaosBorder) {
    final pain = _storyMode == _StoryMode.pain;
    final boxBg = isDark ? const Color(0xFF070A12) : const Color(0xFFF1F5F9);
    return Card.outlined(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: _chaosMode
              ? chaosBorder
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              '// WHY_PACT_EXISTS · 2 AM TRUE STORY',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: Color(0xFFF59E0B),
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'The “Text Yourself on WhatsApp” Trauma',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 12),
            SegmentedButton<_StoryMode>(
              segments: const [
                ButtonSegment(
                  value: _StoryMode.pain,
                  label: Text('WhatsApp Pain'),
                ),
                ButtonSegment(
                  value: _StoryMode.pact,
                  label: Text('PACT Sanity'),
                ),
              ],
              selected: {_storyMode},
              onSelectionChanged: (sel) =>
                  setState(() => _storyMode = sel.first),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: boxBg,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color:
                      (pain ? const Color(0xFFFB7185) : const Color(0xFF34D399))
                          .withValues(alpha: 0.4),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: pain
                    ? const [
                        _StoryStage(
                          title: '1. QR Roulette',
                          color: Color(0xFFFB7185),
                          body: 'Need 1 command on your PC? WhatsApp Web logs you out while your phone is at 2% battery.',
                        ),
                        SizedBox(height: 8),
                        _StoryStage(
                          title: '2. Meme Burial',
                          color: Color(0xFFFBBF24),
                          body: 'Digging under 47 forwarded memes and a PDF from October just to recover one snippet.',
                        ),
                        SizedBox(height: 8),
                        _StoryStage(
                          title: '3. Family Group Panic',
                          color: Color(0xFFFB7185),
                          body: 'Nearly hitting Send on a secret token in the wrong chat. Never again.',
                        ),
                      ]
                    : const [
                        _StoryStage(
                          title: '1-Tap Capture',
                          color: Color(0xFF38BDF8),
                          body: 'Paste straight into SQLite offline. Works even when internet vanishes.',
                        ),
                        SizedBox(height: 8),
                        _StoryStage(
                          title: 'Direct Wi-Fi Sync',
                          color: Color(0xFF34D399),
                          body: 'Encrypted transfer between Phone & PC. Zero QR scans. Zero memes harmed.',
                        ),
                        SizedBox(height: 8),
                        _StoryStage(
                          title: 'Actual Peace',
                          color: Color(0xFF34D399),
                          body: 'Edit cleanly with Notepad++ Mobile tools and go back to sleep.',
                        ),
                      ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              '“Built because WhatsApp self-chat was never a note system.”',
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.5,
                fontStyle: FontStyle.italic,
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildVersionArchive(
    ThemeData theme,
    bool isDark,
    Color primary,
    Color chaosBorder,
  ) {
    final allExpanded = _expandedVersions.length == _majorVersions.length;
    return Card.outlined(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: _chaosMode
              ? chaosBorder
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '// MAJOR_VERSIONS_ONLY',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: primary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'Version History (v16 → v0)',
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
                TextButton(
                  key: const Key('toggle-all-versions'),
                  onPressed: _toggleAllVersions,
                  child: Text(allExpanded ? 'Collapse All' : 'Expand All'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final info in _majorVersions)
              _buildVersionDropdown(info, theme, isDark),
          ],
        ),
      ),
    );
  }

  Widget _buildVersionDropdown(
    _MajorVersionInfo info,
    ThemeData theme,
    bool isDark,
  ) {
    final open = _expandedVersions.contains(info.version);
    return Container(
      key: Key('version-dropdown-${info.version}'),
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF070C17) : const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: open
              ? info.accent.withValues(alpha: 0.65)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Column(
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () {
              setState(() {
                if (open) {
                  _expandedVersions.remove(info.version);
                } else {
                  _expandedVersions.add(info.version);
                }
              });
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color: info.accent.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: info.accent.withValues(alpha: 0.55),
                      ),
                    ),
                    child: Text(
                      info.version,
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: info.accent,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          info.title,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          info.tagline,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 11.5,
                            color: info.accent.withValues(alpha: 0.9),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(open ? Icons.expand_less : Icons.expand_more),
                ],
              ),
            ),
          ),
          if (open)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 14),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: theme.colorScheme.outlineVariant.withValues(
                      alpha: 0.25,
                    ),
                  ),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final entry in info.items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${entry.$1}: ',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: info.accent,
                            ),
                          ),
                          Expanded(
                            child: Text(
                              entry.$2,
                              style: const TextStyle(
                                fontSize: 12.5,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _monoChip(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: color.withValues(alpha: 0.45)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _quirkBox(
    String label,
    String value,
    Color color,
    Color bg,
    Color border,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 10.5,
              color: Color(0xFF94A3B8),
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _MajorVersionInfo {
  const _MajorVersionInfo({
    required this.version,
    required this.title,
    required this.tagline,
    required this.accent,
    required this.items,
  });

  final String version;
  final String title;
  final String tagline;
  final Color accent;
  final List<(String, String)> items;
}

class _StoryStage extends StatelessWidget {
  const _StoryStage({
    required this.title,
    required this.color,
    required this.body,
  });

  final String title;
  final Color color;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 12,
            fontWeight: FontWeight.w800,
            color: color,
          ),
        ),
        const SizedBox(height: 2),
        Text(body, style: const TextStyle(fontSize: 12.5, height: 1.35)),
      ],
    );
  }
}

class _RealmMonolithPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final p1 = Paint()..color = const Color(0xFF0284C7);
    final p2 = Paint()..color = const Color(0xFFD97706);
    final p3 = Paint()..color = const Color(0xFF059669);
    final line = Paint()
      ..color = Colors.white
      ..strokeWidth = size.height * 0.08
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;
    final bw = w * 0.2;
    final r = Radius.circular(bw / 2);

    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.1, h * 0.32, bw, h * 0.58),
        r,
      ),
      p1,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.4, h * 0.1, bw, h * 0.8), r),
      p2,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(w * 0.7, h * 0.22, bw, h * 0.68),
        r,
      ),
      p3,
    );
    canvas.drawLine(
      Offset(w * 0.04, h * 0.56),
      Offset(w * 0.96, h * 0.56),
      line,
    );
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _ArcadeRealmSection extends StatefulWidget {
  const _ArcadeRealmSection({
    required this.onAchievement,
    required this.chaosMode,
    this.sounds = false,
  });

  final ValueChanged<String> onAchievement;
  final bool chaosMode;
  final bool sounds;

  @override
  State<_ArcadeRealmSection> createState() => _ArcadeRealmSectionState();
}

class _ArcadeRealmSectionState extends State<_ArcadeRealmSection> {
  final math.Random _rng = math.Random();
  final FocusNode _snakeFocus = FocusNode();

  _ArcadeMode _mode = _ArcadeMode.snake;

  // Snake State
  int _sCols = 14;
  int _sRows = 10;
  Timer? _snakeTimer;
  bool _snakeRunning = false;
  bool _snakeGameOver = false;
  List<({int x, int y})> _snake = [(x: 5, y: 5), (x: 4, y: 5), (x: 3, y: 5)];
  ({int x, int y}) _dir = (x: 1, y: 0);
  final List<({int x, int y})> _turnQueue = [];
  _SnakeSpeed _snakeSpeed = _SnakeSpeed.chill;
  ({int x, int y, bool golden}) _egg = (x: 10, y: 5, golden: false);
  int _snakeScore = 0;
  int _snakeBest = 0;
  String _snakeStatus =
      'Tap board toward direction, swipe, or use D-Pad. Chill speed active.';

  // Laser State (Chill Easy Edition for Desktop/Windows)
  static const List<
    ({
      String label,
      Color color,
      int hp,
      int dmg,
      double speed,
      int pts,
      String roast,
      bool boss,
    })
  >
  _threatCatalog = [
    (
      label: 'LOGGED OUT QR',
      color: Color(0xFFFB7185),
      hp: 1,
      dmg: 15,
      speed: 1.15,
      pts: 15,
      roast: 'Shattered another expired WhatsApp Web QR!',
      boss: false,
    ),
    (
      label: '47 MEMES',
      color: Color(0xFFFBBF24),
      hp: 1,
      dmg: 15,
      speed: 1.0,
      pts: 20,
      roast: 'Cleared 47 forwarded memes hiding your note!',
      boss: false,
    ),
    (
      label: '1 MISSING ;',
      color: Color(0xFFE879F9),
      hp: 1,
      dmg: 15,
      speed: 1.45,
      pts: 20,
      roast: 'Sniped that tiny demonic missing semicolon!',
      boss: false,
    ),
    (
      label: 'CLOUD \$9/MO',
      color: Color(0xFFF97316),
      hp: 2,
      dmg: 15,
      speed: 0.95,
      pts: 30,
      roast: 'Blocked a sneaky cloud subscription popup!',
      boss: false,
    ),
    (
      label: 'SLEEP AT 4AM',
      color: Color(0xFFA78BFA),
      hp: 2,
      dmg: 15,
      speed: 1.1,
      pts: 30,
      roast: 'Denied sleep deprivation (temporarily)!',
      boss: false,
    ),
    (
      label: "MOM'S GROUP CHAT",
      color: Color(0xFF38BDF8),
      hp: 3,
      dmg: 25,
      speed: 0.75,
      pts: 75,
      roast: "BOSS CLEARED: Rescued your secret key from Mom's Group!",
      boss: true,
    ),
  ];

  Timer? _laserTimer;
  bool _laserRunning = false;
  bool _laserGameOver = false;
  int _laserScore = 0;
  int _laserBest = 0;
  int _laserCombo = 1;
  int _laserHp = 100;
  int _laserWave = 1;
  int _laserTicks = 0;
  int _empCooldown = 0;
  int _snakeCommentStep = 0;
  int _laserCommentStep = 0;
  double _aimX = 280;
  double _aimY = 100;
  double _laserWidth = 420;
  double _laserHeight = 200;
  String _laserStatus =
      'Chill mode tuned! 3x Combo unlocks Twin Overdrive Lasers.';
  final List<_LaserBullet> _bullets = [];
  final List<_LaserThreat> _threats = [];

  @override
  void dispose() {
    _snakeTimer?.cancel();
    _laserTimer?.cancel();
    _snakeFocus.dispose();
    super.dispose();
  }

  void _switchMode(_ArcadeMode mode) {
    if (_snakeRunning) _toggleSnake();
    if (_laserRunning) _toggleLaser();
    setState(() => _mode = mode);
  }

  // --- Snake Controls ---
  void _syncBoardDimensions(double maxWidth) {
    final targetCols = maxWidth < 460 ? 14 : 18;
    final targetRows = maxWidth < 460 ? 10 : 11;
    if (targetCols == _sCols && targetRows == _sRows) return;
    _sCols = targetCols;
    _sRows = targetRows;
    _snake = _snake.map((s) => (x: s.x % _sCols, y: s.y % _sRows)).toList();
    if (_egg.x >= _sCols || _egg.y >= _sRows) {
      _spawnEgg();
    }
  }

  void _spawnEgg() {
    for (var i = 0; i < 60; i++) {
      final ex = _rng.nextInt(_sCols);
      final ey = _rng.nextInt(_sRows);
      if (!_snake.any((s) => s.x == ex && s.y == ey)) {
        _egg = (x: ex, y: ey, golden: _rng.nextDouble() < 0.22);
        return;
      }
    }
  }

  void _steerSnake(int dx, int dy) {
    if (!_snakeRunning && !_snakeGameOver) return;
    final ref = _turnQueue.isEmpty ? _dir : _turnQueue.last;
    if (ref.x == dx && ref.y == dy) return;
    if (dx != 0 && ref.x == -dx) return;
    if (dy != 0 && ref.y == -dy) return;
    if (_turnQueue.length < 2) {
      _turnQueue.add((x: dx, y: dy));
    }
  }

  void _steerSnakeByTap(Offset localPos, Size boardSize) {
    if (!_snakeRunning) return;
    final cw = boardSize.width / _sCols;
    final ch = boardSize.height / _sRows;
    final cell = math.min(cw, ch);
    final ox = (boardSize.width - _sCols * cell) / 2;
    final oy = (boardSize.height - _sRows * cell) / 2;

    final hx = ox + (_snake.first.x + 0.5) * cell;
    final hy = oy + (_snake.first.y + 0.5) * cell;
    final dx = localPos.dx - hx;
    final dy = localPos.dy - hy;
    final current = _turnQueue.isEmpty ? _dir : _turnQueue.last;

    if (current.x != 0) {
      if (dy.abs() > 8) {
        _steerSnake(0, dy > 0 ? 1 : -1);
      }
    } else {
      if (dx.abs() > 8) {
        _steerSnake(dx > 0 ? 1 : -1, 0);
      }
    }
  }

  void _restartSnakeTimer() {
    _snakeTimer?.cancel();
    if (!_snakeRunning) return;
    _snakeTimer = Timer.periodic(
      Duration(milliseconds: _snakeSpeed.intervalMs),
      (_) => _stepSnake(),
    );
  }

  void _setSnakeSpeed(_SnakeSpeed speed) {
    if (_snakeSpeed == speed) return;
    setState(() => _snakeSpeed = speed);
    _restartSnakeTimer();
  }

  void _toggleSnake() {
    if (_snakeRunning) {
      _snakeTimer?.cancel();
      setState(() => _snakeRunning = false);
      return;
    }
    if (_snakeGameOver) {
      _snake = [(x: 5, y: 5), (x: 4, y: 5), (x: 3, y: 5)];
      _dir = (x: 1, y: 0);
      _turnQueue.clear();
      _snakeScore = 0;
      _snakeGameOver = false;
      _spawnEgg();
    }
    _snakeFocus.requestFocus();
    setState(() {
      _snakeRunning = true;
      _snakeStatus =
          'Eat Note Eggs! Walls wrap cleanly (${_snakeSpeed.label} mode).';
    });
    _restartSnakeTimer();
  }

  void _stepSnake() {
    if (!mounted || !_snakeRunning) return;
    setState(() {
      if (_turnQueue.isNotEmpty) {
        _dir = _turnQueue.removeAt(0);
      }
      final nx = (_snake.first.x + _dir.x + _sCols) % _sCols;
      final ny = (_snake.first.y + _dir.y + _sRows) % _sRows;
      final willEat = nx == _egg.x && ny == _egg.y;

      final bodyToCheck = willEat
          ? _snake.sublist(1)
          : _snake.sublist(1, math.max(1, _snake.length - 1));
      final rawX = _snake.first.x + _dir.x;
      final rawY = _snake.first.y + _dir.y;
      if (rawX != nx || rawY != ny) {
        // Passing through a wall: a light bump on phones.
        HapticFeedback.selectionClick();
      }
      if (bodyToCheck.any((seg) => seg.x == nx && seg.y == ny)) {
        _snakeRunning = false;
        _snakeGameOver = true;
        _snakeTimer?.cancel();
        HapticFeedback.heavyImpact();
        _snakeStatus = _snakeScore < 40
            ? 'Bit your own tail at $_snakeScore pts! Classic Nokia trauma.'
            : _snakeScore < 120
            ? 'Length ${_snake.length} ($_snakeScore pts)! Tangled in spaghetti code.'
            : 'Snake Monarch ($_snakeScore pts)! Officially slithering instead of writing notes.';
        return;
      }

      _snake.insert(0, (x: nx, y: ny));
      if (willEat) {
        final pts = _egg.golden ? 30 : 10;
        _snakeScore += pts;
        if (_snakeScore > _snakeBest) _snakeBest = _snakeScore;
        final meal = fakeNoteTitles[_snakeCommentStep % fakeNoteTitles.length];
        _snakeStatus =
            '${ArcadeCommentary.commentForScore(score: _snakeScore, step: _snakeCommentStep++, pointsAdded: pts, golden: _egg.golden)} Ate: “$meal”.';
        aboutClick(widget.sounds);
        if (_snake.length == 8) {
          widget.onAchievement(
            'SQLITE SERPENT: Reached length 8 without hitting a single cloud.',
          );
        }
        if (_snakeScore >= 100) {
          widget.onAchievement('EGG HUNTER: 100+ pts in Cyber Snake!');
        }
        _spawnEgg();
      } else {
        _snake.removeLast();
      }
    });
  }

  // --- Laser Controls ---
  void _toggleLaser() {
    if (_laserRunning) {
      _laserTimer?.cancel();
      setState(() => _laserRunning = false);
      return;
    }
    if (_laserGameOver) {
      _laserScore = 0;
      _laserCombo = 1;
      _laserHp = 100;
      _laserWave = 1;
      _laserTicks = 0;
      _empCooldown = 0;
      _bullets.clear();
      _threats.clear();
      _laserGameOver = false;
    }
    setState(() {
      _laserRunning = true;
      _laserStatus = 'Chill Laser Mode LIVE! Sweep cursor across threats.';
    });
    _laserTimer?.cancel();
    _laserTimer = Timer.periodic(
      const Duration(milliseconds: 22),
      (_) => _stepLaser(),
    );
  }

  void _triggerEmp() {
    if (!_laserRunning || _empCooldown > 0) return;
    setState(() {
      _empCooldown = 360;
      final count = _threats.length;
      for (final threat in _threats) {
        _laserScore += threat.pts * _laserCombo;
      }
      if (_laserScore > _laserBest) _laserBest = _laserScore;
      _threats.clear();
      _laserStatus = 'EMP BLAST! Vaporized $count nightmares cleanly!';
      if (count >= 3) {
        widget.onAchievement(
          'OVERKILL ENGINEER: Cleared $count threats with one EMP blast!',
        );
      }
    });
  }

  void _stepLaser() {
    if (!mounted || !_laserRunning) return;
    setState(() {
      _laserTicks++;
      if (_empCooldown > 0) _empCooldown--;
      _laserWave = math.min(8, 1 + _laserTicks ~/ 500);

      final tx = 28.0;
      final ty = _laserHeight / 2;
      final angle = math.atan2(_aimY - ty, _aimX - tx);

      final fireModulo = _laserCombo >= 3 ? 6 : 9;
      if (_laserTicks % fireModulo == 0) {
        const spd = 7.5;
        if (_laserCombo >= 3) {
          _bullets.add(
            _LaserBullet(
              x: tx + math.cos(angle) * 14,
              y: ty - 6 + math.sin(angle) * 14,
              vx: math.cos(angle) * spd,
              vy: math.sin(angle) * spd,
              color: const Color(0xFFE879F9),
            ),
          );
          _bullets.add(
            _LaserBullet(
              x: tx + math.cos(angle) * 14,
              y: ty + 6 + math.sin(angle) * 14,
              vx: math.cos(angle) * spd,
              vy: math.sin(angle) * spd,
              color: const Color(0xFF38BDF8),
            ),
          );
        } else {
          _bullets.add(
            _LaserBullet(
              x: tx + math.cos(angle) * 16,
              y: ty + math.sin(angle) * 16,
              vx: math.cos(angle) * spd,
              vy: math.sin(angle) * spd,
              color: const Color(0xFF38BDF8),
            ),
          );
        }
      }

      final spawnInterval = math.max(24, 46 - (_laserWave - 1) * 3);
      if (_laserTicks % spawnInterval == 0) {
        final tpl = _threatCatalog[_rng.nextInt(_threatCatalog.length)];
        _threats.add(
          _LaserThreat(
            label: tpl.label,
            color: tpl.color,
            hp: tpl.hp,
            maxHp: tpl.hp,
            dmg: tpl.dmg,
            speed: tpl.speed * (1 + (_laserWave - 1) * 0.08),
            pts: tpl.pts,
            roast: tpl.roast,
            boss: tpl.boss,
            x: _laserWidth + 50,
            y: 24 + _rng.nextDouble() * math.max(40, _laserHeight - 48),
          ),
        );
      }

      for (var i = _bullets.length - 1; i >= 0; i--) {
        final b = _bullets[i];
        b.x += b.vx;
        b.y += b.vy;
        if (b.x > _laserWidth + 12 || b.y < -12 || b.y > _laserHeight + 12) {
          _bullets.removeAt(i);
        }
      }

      for (var i = _threats.length - 1; i >= 0; i--) {
        final t = _threats[i];
        t.x -= t.speed;

        var destroyed = false;
        for (var j = _bullets.length - 1; j >= 0; j--) {
          final b = _bullets[j];
          if ((b.x - t.x).abs() <= 46 && (b.y - t.y).abs() <= 16) {
            _bullets.removeAt(j);
            t.hp--;
            if (t.hp <= 0) {
              destroyed = true;
              _laserCombo = math.min(_laserCombo + 1, 6);
              final gained = t.pts * _laserCombo;
              _laserScore += gained;
              if (_laserScore > _laserBest) _laserBest = _laserScore;
              _laserStatus = ArcadeCommentary.commentForScore(
                score: _laserScore,
                step: _laserCommentStep++,
                pointsAdded: gained,
              );
              if (_laserScore >= 150) {
                widget.onAchievement(
                  'CERTIFIED QR SLAYER: 150+ pts. WhatsApp Web fears you.',
                );
              }
              if (_laserCombo == 3) {
                widget.onAchievement('TWIN OVERDRIVE: 3x Combo unlocked!');
              }
              _threats.removeAt(i);
            }
            break;
          }
        }
        if (destroyed) continue;

        if (t.x - 42 <= tx + 18) {
          _laserHp -= t.dmg;
          _laserCombo = 1;
          final killer = t.label;
          _threats.removeAt(i);
          _laserStatus = '$killer slipped past (-${t.dmg}% shield)!';
          if (_laserHp <= 0) {
            _laserHp = 0;
            _laserRunning = false;
            _laserGameOver = true;
            _laserTimer?.cancel();
            _laserStatus =
                'GAME OVER! Breached by $killer at $_laserScore pts. Local SQLite is fine.';
            return;
          }
        }
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final showSwitcher = !Platform.isAndroid;

    return Card.outlined(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(
          color: widget.chaosMode
              ? const Color(0xFFFF2A85)
              : theme.colorScheme.outlineVariant.withValues(alpha: 0.35),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 10,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '// ARCADE_REALM · NO WIFI REQUIRED',
                      style: TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF34D399),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _mode == _ArcadeMode.snake
                          ? 'Cyber Snake & Note Eggs'
                          : 'Zero-Cloud Laser Defense (Chill Edition)',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
                if (showSwitcher)
                  SegmentedButton<_ArcadeMode>(
                    segments: const [
                      ButtonSegment(
                        value: _ArcadeMode.snake,
                        label: Text('Snake & Egg'),
                      ),
                      ButtonSegment(
                        value: _ArcadeMode.laser,
                        label: Text('Laser Defense'),
                      ),
                    ],
                    selected: {_mode},
                    onSelectionChanged: (sel) => _switchMode(sel.first),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (_mode == _ArcadeMode.snake)
              _buildSnakePanel(theme)
            else
              _buildLaserPanel(theme),
          ],
        ),
      ),
    );
  }

  Widget _buildSnakePanel(ThemeData theme) {
    Offset? panAnchor;
    return KeyboardListener(
      focusNode: _snakeFocus,
      onKeyEvent: (event) {
        if (event is! KeyDownEvent || !_snakeRunning) return;
        final key = event.logicalKey;
        if (key == LogicalKeyboardKey.arrowUp ||
            key == LogicalKeyboardKey.keyW) {
          _steerSnake(0, -1);
        } else if (key == LogicalKeyboardKey.arrowDown ||
            key == LogicalKeyboardKey.keyS) {
          _steerSnake(0, 1);
        } else if (key == LogicalKeyboardKey.arrowLeft ||
            key == LogicalKeyboardKey.keyA) {
          _steerSnake(-1, 0);
        } else if (key == LogicalKeyboardKey.arrowRight ||
            key == LogicalKeyboardKey.keyD) {
          _steerSnake(1, 0);
        }
      },
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _hudPill('SCORE: $_snakeScore', const Color(0xFF38BDF8)),
                  _hudPill('LEN: ${_snake.length}', const Color(0xFF34D399)),
                  _hudPill('BEST: $_snakeBest', const Color(0xFFA855F7)),
                ],
              ),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  for (final sp in _SnakeSpeed.values)
                    ChoiceChip(
                      key: Key('snake-speed-${sp.name}'),
                      label: Text(sp.label),
                      selected: _snakeSpeed == sp,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => _setSnakeSpeed(sp),
                    ),
                  FilledButton.icon(
                    key: const Key('snake-play-btn'),
                    onPressed: _toggleSnake,
                    icon: Icon(_snakeRunning ? Icons.pause : Icons.play_arrow),
                    label: Text(
                      _snakeRunning
                          ? 'PAUSE'
                          : _snakeGameOver
                          ? 'RETRY SNAKE'
                          : 'PLAY SNAKE',
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            height: 220,
            decoration: BoxDecoration(
              color: const Color(0xFF04070D),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(
                color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: LayoutBuilder(
              builder: (context, constraints) {
                _syncBoardDimensions(constraints.maxWidth);
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (details) => _steerSnakeByTap(
                    details.localPosition,
                    constraints.biggest,
                  ),
                  onPanStart: (details) => panAnchor = details.localPosition,
                  onPanUpdate: (details) {
                    if (!_snakeRunning) return;
                    final anchor = panAnchor ?? details.localPosition;
                    final d = details.localPosition - anchor;
                    if (d.dx.abs() >= 18 || d.dy.abs() >= 18) {
                      if (d.dx.abs() > d.dy.abs()) {
                        _steerSnake(d.dx > 0 ? 1 : -1, 0);
                      } else {
                        _steerSnake(0, d.dy > 0 ? 1 : -1);
                      }
                      panAnchor = details.localPosition;
                    }
                  },
                  onPanEnd: (_) => panAnchor = null,
                  child: CustomPaint(
                    painter: _SnakePainter(
                      cols: _sCols,
                      rows: _sRows,
                      snake: _snake,
                      egg: _egg,
                    ),
                    child: const SizedBox.expand(),
                  ),
                );
              },
            ),
          ),
          const SizedBox(height: 10),
          Text(
            '> $_snakeStatus',
            style: TextStyle(
              fontFamily: 'monospace',
              fontSize: 12,
              color: _snakeGameOver
                  ? const Color(0xFFFB7185)
                  : theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                _dpadButton(
                  Icons.keyboard_arrow_up,
                  'Snake Up',
                  () => _steerSnake(0, -1),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _dpadButton(
                      Icons.keyboard_arrow_left,
                      'Snake Left',
                      () => _steerSnake(-1, 0),
                    ),
                    const SizedBox(width: 8),
                    _dpadButton(
                      Icons.keyboard_arrow_down,
                      'Snake Down',
                      () => _steerSnake(0, 1),
                    ),
                    const SizedBox(width: 8),
                    _dpadButton(
                      Icons.keyboard_arrow_right,
                      'Snake Right',
                      () => _steerSnake(1, 0),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLaserPanel(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _hudPill('WAVE $_laserWave', const Color(0xFFFBBF24)),
                _hudPill('SCORE: $_laserScore', const Color(0xFF38BDF8)),
                _hudPill('BEST: $_laserBest', const Color(0xFFA855F7)),
                _hudPill('SHIELD: $_laserHp%', const Color(0xFF34D399)),
              ],
            ),
            Wrap(
              spacing: 8,
              children: [
                OutlinedButton(
                  key: const Key('laser-emp-btn'),
                  onPressed: _laserRunning && _empCooldown == 0
                      ? _triggerEmp
                      : null,
                  child: Text(
                    _empCooldown > 0 ? '${(_empCooldown / 45).ceil()}s' : 'EMP',
                  ),
                ),
                FilledButton.icon(
                  key: const Key('laser-play-btn'),
                  onPressed: _toggleLaser,
                  icon: Icon(_laserRunning ? Icons.pause : Icons.play_arrow),
                  label: Text(
                    _laserRunning
                        ? 'PAUSE'
                        : _laserGameOver
                        ? 'RETRY LASER'
                        : 'PLAY LASER',
                  ),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 10),
        Container(
          height: 210,
          decoration: BoxDecoration(
            color: const Color(0xFF04070D),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: theme.colorScheme.outlineVariant.withValues(alpha: 0.4),
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: LayoutBuilder(
            builder: (context, constraints) {
              _laserWidth = constraints.maxWidth;
              _laserHeight = constraints.maxHeight;
              return MouseRegion(
                onHover: (event) {
                  _aimX = event.localPosition.dx;
                  _aimY = event.localPosition.dy;
                },
                child: GestureDetector(
                  onPanUpdate: (details) {
                    _aimX = details.localPosition.dx;
                    _aimY = details.localPosition.dy;
                  },
                  onTapDown: (details) {
                    _aimX = details.localPosition.dx;
                    _aimY = details.localPosition.dy;
                  },
                  child: CustomPaint(
                    painter: _LaserPainter(
                      aimX: _aimX,
                      aimY: _aimY,
                      combo: _laserCombo,
                      bullets: _bullets,
                      threats: _threats,
                    ),
                    child: const SizedBox.expand(),
                  ),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '> $_laserStatus',
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 12,
            color: _laserGameOver
                ? const Color(0xFFFB7185)
                : theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }

  Widget _hudPill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }

  Widget _dpadButton(IconData icon, String tooltip, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.all(2),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Tooltip(
          message: tooltip,
          child: Container(
            width: 54,
            height: 46,
            decoration: BoxDecoration(
              color: const Color(0xFF0D1526),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: const Color(0xFF334155)),
            ),
            child: Icon(icon, size: 24, color: const Color(0xFF38BDF8)),
          ),
        ),
      ),
    );
  }
}

class _SnakePainter extends CustomPainter {
  _SnakePainter({
    required this.cols,
    required this.rows,
    required this.snake,
    required this.egg,
  });

  final int cols;
  final int rows;
  final List<({int x, int y})> snake;
  final ({int x, int y, bool golden}) egg;

  @override
  void paint(Canvas canvas, Size size) {
    final cw = size.width / cols;
    final ch = size.height / rows;
    final cell = math.min(cw, ch);
    final ox = (size.width - cols * cell) / 2;
    final oy = (size.height - rows * cell) / 2;

    final gridPaint = Paint()
      ..color = const Color(0xFF38BDF8).withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (var x = 0; x <= cols; x++) {
      final px = ox + x * cell;
      canvas.drawLine(Offset(px, oy), Offset(px, oy + rows * cell), gridPaint);
    }
    for (var y = 0; y <= rows; y++) {
      final py = oy + y * cell;
      canvas.drawLine(Offset(ox, py), Offset(ox + cols * cell, py), gridPaint);
    }

    final eggColor = egg.golden
        ? const Color(0xFFFBBF24)
        : const Color(0xFFFB7185);
    canvas.drawOval(
      Rect.fromCenter(
        center: Offset(ox + (egg.x + 0.5) * cell, oy + (egg.y + 0.5) * cell),
        width: cell * 0.62,
        height: cell * 0.78,
      ),
      Paint()..color = eggColor,
    );

    for (var i = snake.length - 1; i >= 0; i--) {
      final seg = snake[i];
      final color = i == 0
          ? const Color(0xFF38BDF8)
          : i.isEven
          ? const Color(0xFF34D399)
          : const Color(0xFF059669);
      canvas.drawRRect(
        RRect.fromRectAndRadius(
          Rect.fromLTWH(
            ox + seg.x * cell + 1.5,
            oy + seg.y * cell + 1.5,
            cell - 3,
            cell - 3,
          ),
          Radius.circular(i == 0 ? 5 : 3),
        ),
        Paint()..color = color,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SnakePainter oldDelegate) => true;
}

class _LaserBullet {
  _LaserBullet({
    required this.x,
    required this.y,
    required this.vx,
    required this.vy,
    required this.color,
  });

  double x;
  double y;
  final double vx;
  final double vy;
  final Color color;
}

class _LaserThreat {
  _LaserThreat({
    required this.label,
    required this.color,
    required this.hp,
    required this.maxHp,
    required this.dmg,
    required this.speed,
    required this.pts,
    required this.roast,
    required this.boss,
    required this.x,
    required this.y,
  });

  final String label;
  final Color color;
  int hp;
  final int maxHp;
  final int dmg;
  final double speed;
  final int pts;
  final String roast;
  final bool boss;
  double x;
  double y;
}

class _LaserPainter extends CustomPainter {
  _LaserPainter({
    required this.aimX,
    required this.aimY,
    required this.combo,
    required this.bullets,
    required this.threats,
  });

  final double aimX;
  final double aimY;
  final int combo;
  final List<_LaserBullet> bullets;
  final List<_LaserThreat> threats;

  @override
  void paint(Canvas canvas, Size size) {
    final tx = 28.0;
    final ty = size.height / 2;
    final angle = math.atan2(aimY - ty, aimX - tx);

    canvas.drawLine(
      Offset(tx + 18, 0),
      Offset(tx + 18, size.height),
      Paint()..color = const Color(0xFF38BDF8).withValues(alpha: 0.22),
    );
    canvas.drawLine(
      Offset(tx, ty),
      Offset(aimX, aimY),
      Paint()
        ..color =
            (combo >= 3 ? const Color(0xFFE879F9) : const Color(0xFF38BDF8))
                .withValues(alpha: 0.28)
        ..strokeWidth = 1.2,
    );

    canvas.save();
    canvas.translate(tx, ty);
    canvas.rotate(angle);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTWH(-12, -12, 24, 24),
        const Radius.circular(6),
      ),
      Paint()
        ..color = combo >= 3 ? const Color(0xFFE879F9) : const Color(0xFF38BDF8)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2,
    );
    canvas.drawRect(
      const Rect.fromLTWH(8, -3, 12, 6),
      Paint()..color = const Color(0xFF38BDF8),
    );
    canvas.restore();

    for (final b in bullets) {
      canvas.drawCircle(Offset(b.x, b.y), 3.5, Paint()..color = b.color);
    }

    for (final t in threats) {
      final w = t.label.length * 7.2 + 16;
      final h = t.boss ? 28.0 : 22.0;
      final rect = Rect.fromCenter(
        center: Offset(t.x, t.y),
        width: w,
        height: h,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(7)),
        Paint()..color = const Color(0xFF080C16),
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(rect, const Radius.circular(7)),
        Paint()
          ..color = t.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = t.boss ? 2.2 : 1.5,
      );
      final tp = TextPainter(
        text: TextSpan(
          text: t.label,
          style: TextStyle(
            fontFamily: 'monospace',
            fontSize: 10.5,
            fontWeight: FontWeight.w700,
            color: t.color,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(t.x - tp.width / 2, t.y - tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(covariant _LaserPainter oldDelegate) => true;
}

/// The third press of DO NOT PRESS: a fake countdown that defuses itself.
class _SelfDestructDialog extends StatefulWidget {
  const _SelfDestructDialog();

  @override
  State<_SelfDestructDialog> createState() => _SelfDestructDialogState();
}

class _SelfDestructDialogState extends State<_SelfDestructDialog> {
  int _left = 5;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() => _left--);
      if (_left <= 0) _timer?.cancel();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    key: const Key('self-destruct-dialog'),
    title: Text(_left > 0 ? 'SELF-DESTRUCT IN $_left' : 'Just kidding.'),
    content: Text(
      _left > 0
          ? 'You pressed it three times. There is no self-destruct. There never was.'
          : 'Your notes are fine. They were always fine. Please stop pressing that.',
    ),
    actions: [
      FilledButton(
        key: const Key('self-destruct-close'),
        onPressed: () => Navigator.pop(context),
        child: Text(_left > 0 ? 'Abort' : 'I promise'),
      ),
    ],
  );
}
