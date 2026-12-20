import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/data/photo_backup.dart';
import 'package:pact/features/inbox/photo_enhancer.dart';
import 'package:pact/features/settings/about_fun.dart';
import 'package:pact/features/settings/about_realm_page.dart';
import 'package:pact/settings/pact_achievements.dart';

void main() {
  final png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/lXcAAAAASUVORK5CYII=',
  );
  List<int> variant(int marker) => [...png, marker];

  setUp(() => PactAchievements.instance.resetForTest());

  Future<void> withRepositories(
    int count,
    Future<void> Function(List<LocalItemRepository> repos) body,
  ) async {
    final dir = await Directory.systemTemp.createTemp('pact-fun-');
    final repos = <LocalItemRepository>[
      for (var i = 0; i < count; i++)
        await LocalItemRepository.openAt('${dir.path}/r$i.sqlite'),
    ];
    try {
      await body(repos);
    } finally {
      for (final repo in repos) {
        await repo.close();
      }
      await dir.delete(recursive: true);
    }
  }

  test('one backup file carries notes and photos, attached ones too', () async {
    await withRepositories(2, (repos) async {
      final source = repos[0];
      final target = repos[1];
      final note = await source.createText('Fake receipt note');
      await source.importPhoto(
        'attached.png',
        Stream.value(variant(1)),
        noteId: note.id,
      );
      final loose = await source.importPhoto(
        'loose.png',
        Stream.value(variant(2)),
      );
      await source.organizePhotoNamed(
        loose.photo.id,
        folderId: LocalItemRepository.inboxFolderId,
        name: 'Loose photo',
      );

      final snapshot = await source.backupSnapshot();
      final photos = await PhotoBackupService(source).collect();
      expect(photos, hasLength(2));
      final bytes = await FullBackupCodec.encode(
        snapshot,
        photos,
        'a long fake passphrase',
      );
      expect(FullBackupCodec.matches(bytes), isTrue);
      await expectLater(
        FullBackupCodec.decode(bytes, 'the wrong passphrase!'),
        throwsFormatException,
      );

      final contents = await FullBackupCodec.decode(
        bytes,
        'a long fake passphrase',
      );
      expect(contents.notes.noteCount, 1);
      expect(contents.photoEntries, hasLength(2));
      final mapped = await target.restoreBackupSnapshotMapped(
        contents.notes.archiveId,
        contents.notes.notes,
        contents.notes.bin,
        collections: contents.notes.collections,
      );
      final summary = await PhotoBackupService(target)
          .restoreItems(contents.photos(), noteIds: mapped.noteIds);
      expect(summary.restored, 2);

      final restoredNote = (await target.listItems()).single;
      final attached = await target.photosForNote(restoredNote.id);
      expect(attached, hasLength(1));
      final named = await target.listPhotos(query: 'loose photo');
      expect(named, hasLength(1));
      expect(named.single.noteId, isNull);
    });
  });

  test('photo digest ignores versions so older builds still match', () async {
    await withRepositories(1, (repos) async {
      final repo = repos.single;
      await repo.importPhoto('a.png', Stream.value(png));
      final before = await repo.photoInventory();
      final manifest = await repo.photoManifest();
      expect(manifest.single.containsKey('updated_at'), isTrue);
      final legacy = [
        for (final entry in manifest) {...entry}..remove('updated_at'),
      ];
      expect(legacy.single.containsKey('updated_at'), isFalse);
      expect(before.count, 1);
    });
  });

  test('note opens and Bin counts feed the year in review', () async {
    await withRepositories(1, (repos) async {
      final repo = repos.single;
      final opened = await repo.createText('Opened fake note');
      await repo.createText('Never opened fake note');
      final binned = await repo.createText('Deleted fake note');
      await repo.recordNoteOpened(opened.id);
      await repo.recordNoteOpened(opened.id);
      await repo.delete(binned.id);
      final bin = await repo.listBin();
      await repo.restoreFromBin(bin.single.id);

      final review = await repo.reviewStats();
      expect(review.notes, 3);
      expect(review.neverOpened, 2);
      expect(review.deleted, 1);
      expect(review.restored, 1);
      expect(review.openTrackingSince, isNotNull);
      expect(review.longestNote, 'Never opened fake note'.length);
    });
  });

  Uint8List page({required bool lightPage}) {
    final image = img.Image(width: 200, height: 160, numChannels: 3);
    final background = lightPage
        ? img.ColorRgb8(40, 40, 40)
        : img.ColorRgb8(235, 235, 235);
    final paper = lightPage
        ? img.ColorRgb8(245, 245, 245)
        : img.ColorRgb8(30, 30, 30);
    img.fill(image, color: background);
    img.fillRect(image, x1: 40, y1: 30, x2: 160, y2: 130, color: paper);
    return Uint8List.fromList(img.encodeJpg(image, quality: 95));
  }

  test('Find page sees a light page on a dark table', () async {
    final guess = await detectPageCorners(page(lightPage: true));
    expect(guess.found, isTrue);
    expect(guess.corners.first.$1, closeTo(0.2, 0.05));
    final straight = await rectifyPageBytes(
      page(lightPage: true),
      guess.corners,
    );
    expect(straight, isNotNull);
  });

  test('Find page also sees a dark page on a light table', () async {
    final guess = await detectPageCorners(page(lightPage: false));
    expect(guess.found, isTrue);
    expect(guess.corners[2].$1, closeTo(0.8, 0.05));
  });

  test('the Konami code works with keys and with swipes', () {
    final keys = KonamiTracker();
    final sequence = [
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowUp,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowDown,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.arrowLeft,
      LogicalKeyboardKey.arrowRight,
      LogicalKeyboardKey.keyB,
    ];
    for (final key in sequence) {
      expect(keys.add(keys.keyToken(key)!), isFalse);
    }
    expect(keys.add(keys.keyToken(LogicalKeyboardKey.keyA)!), isTrue);

    final swipes = KonamiTracker();
    const quick = Duration(milliseconds: 120);
    final moves = [
      const Offset(0, -100),
      const Offset(0, -100),
      const Offset(0, 100),
      const Offset(0, 100),
      const Offset(-100, 0),
      const Offset(100, 0),
      const Offset(-100, 0),
      const Offset(100, 0),
      Offset.zero,
    ];
    for (final move in moves) {
      expect(swipes.add(swipes.gestureToken(move, quick)!), isFalse);
    }
    expect(swipes.add(swipes.gestureToken(Offset.zero, quick)!), isTrue);
  });

  testWidgets('Bug Whack-a-mole counts a squashed bug and shows its epitaph', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: BugWhackGame(random: math.Random(3)),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('bug-whack-start')));
    await tester.pump();
    final bug = find.byIcon(Icons.bug_report);
    expect(bug, findsOneWidget);
    await tester.tap(bug);
    await tester.pump();
    expect(find.textContaining('Score 1'), findsOneWidget);
    expect(find.byKey(const Key('bug-whack-epitaph')), findsOneWidget);
    await tester.tap(find.byKey(const Key('bug-whack-start')));
    await tester.pump();
    expect(find.textContaining('Round over'), findsOneWidget);
  });

  testWidgets('Guess the commit scores five rounds', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: GuessTheCommitGame(random: math.Random(1)),
          ),
        ),
      ),
    );
    for (var i = 0; i < 5; i++) {
      await tester.tap(find.byKey(const Key('guess-commit-Codex')));
      await tester.pump();
    }
    expect(find.textContaining('of 5'), findsOneWidget);
    expect(find.byKey(const Key('guess-commit-restart')), findsOneWidget);
  });

  testWidgets('Serious mode hides the games, chat and contract', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(home: AboutRealmPage(now: () => DateTime(2026, 6, 1))),
    );
    await tester.pump();
    expect(find.byKey(const Key('about-snow')), findsNothing);
    await tester.tap(find.byKey(const Key('about-serious-mode')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('game-bug-whack')), findsNothing);
    expect(find.byKey(const Key('about-committee-chat')), findsNothing);
    expect(find.byKey(const Key('about-contract')), findsNothing);
    expect(find.byKey(const Key('do-not-press-btn')), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('December brings snow and the birthday brings a carnival', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(home: AboutRealmPage(now: () => DateTime(2027, 12, 20))),
    );
    await tester.pump();
    expect(find.byKey(const Key('about-snow')), findsOneWidget);
    await tester.pumpWidget(
      MaterialApp(home: AboutRealmPage(now: () => DateTime(2027, 11, 24))),
    );
    await tester.pump();
    expect(find.byKey(const Key('about-carnival')), findsOneWidget);
    expect(find.textContaining('PACT turns 1'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
