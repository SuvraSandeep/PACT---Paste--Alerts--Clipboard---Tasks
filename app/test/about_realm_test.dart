import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/app/pact_app.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/settings/about_realm_page.dart';
import 'package:pact/features/settings/arcade_commentary.dart';
import 'package:pact/features/settings/settings_panel.dart';
import 'package:pact/settings/appearance_settings.dart';

class _StubStore implements ItemStore {
  @override
  Future<LocalItem> createText(String body) => throw UnimplementedError();

  @override
  Future<bool> pasteTextIfAbsent(String body) => throw UnimplementedError();

  @override
  Future<List<LocalItem>> listItems({String query = ''}) async => [];

  @override
  Future<void> updateText(String id, String body) async {}

  @override
  Future<void> setPinned(String id, {required bool pinned}) async {}

  @override
  Future<void> delete(String id) async {}

  @override
  Future<List<BinnedItem>> listBin({String query = ''}) async => [];

  @override
  Future<LocalItem> restoreFromBin(String id) => throw UnimplementedError();

  @override
  Future<int> restoreAllFromBin() async => 0;

  @override
  Future<void> deleteForever(String id) async {}

  @override
  Future<void> emptyBin() async {}

  @override
  Future<void> close() async {}
}

class _StubAppearanceStore implements AppearanceStore {
  AppearanceSettings value = const AppearanceSettings();

  @override
  Future<AppearanceSettings> load() async => value;

  @override
  Future<void> save(AppearanceSettings settings) async => value = settings;
}

Future<void> _centerAndTap(
  WidgetTester tester,
  Finder finder,
  Finder scrollable,
) async {
  await tester.scrollUntilVisible(finder, 200, scrollable: scrollable);
  await Scrollable.ensureVisible(tester.element(finder), alignment: 0.45);
  await tester.pumpAndSettle();
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'Settings opens AboutRealmPage with creator dossier, 55 excuses, WhatsApp story, and major version dropdowns',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        PactApp(
          openRepository: () async => _StubStore(),
          appearanceStore: _StubAppearanceStore(),
        ),
      );
      await tester.pumpAndSettle();

      final drawerBtn = find.byKey(const Key('mobile-drawer-btn'));
      if (drawerBtn.evaluate().isNotEmpty) {
        await tester.tap(drawerBtn);
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();

      final settingsScroll = find.descendant(
        of: find.byType(SettingsPanel),
        matching: find.byType(Scrollable),
      );
      await _centerAndTap(
        tester,
        find.byKey(const Key('open-about-realm')),
        settingsScroll,
      );

      expect(find.byType(AboutRealmPage), findsOneWidget);
      expect(find.text('Personal Archive & Collaboration Tool'), findsWidgets);
      expect(find.text('Suvra Sandeep Dwibedy'), findsOneWidget);
      expect(find.text('ENGINEER'), findsOneWidget);
      expect(find.text('suvra.stg@gmail.com'), findsOneWidget);
      expect(
        find.textContaining('software designing is an art'),
        findsOneWidget,
      );
      expect(find.text('#01 / 55'), findsOneWidget);

      final realmScroll = find
          .descendant(
            of: find.byType(AboutRealmPage),
            matching: find.byType(Scrollable),
          )
          .first;

      // Roll Dev Excuse
      await _centerAndTap(
        tester,
        find.byKey(const Key('roll-excuse-btn')),
        realmScroll,
      );
      expect(find.text('#01 / 55'), findsNothing);

      // WhatsApp vs PACT toggle
      await _centerAndTap(tester, find.text('PACT Sanity'), realmScroll);
      expect(find.text('Direct Wi-Fi Sync'), findsOneWidget);

      // Scroll back to top and test 5-Tap Monolith Core Unlock + DO NOT PRESS
      await tester.scrollUntilVisible(
        find.byKey(const Key('about-monolith-core')),
        -300,
        scrollable: realmScroll,
      );
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const Key('about-monolith-core'))),
        alignment: 0.3,
      );
      await tester.pumpAndSettle();
      for (var i = 0; i < 7; i++) {
        await tester.tap(find.byKey(const Key('about-monolith-core')));
        await tester.pump();
      }
      await tester.pumpAndSettle();
      // Seven taps open the hidden room; leaving it shows the Truth Log.
      expect(find.byKey(const Key('secret-room')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('secret-room-leave')));
      await tester.tap(find.byKey(const Key('secret-room-leave')));
      await tester.pumpAndSettle();
      expect(find.byType(AboutRealmPage), findsOneWidget);

      // DO NOT PRESS toggles chaos warning banner & stops cleanly
      await tester.tap(find.byKey(const Key('do-not-press-btn')));
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('chaos-warning-banner')), findsOneWidget);
      await tester.tap(find.text('STOP SHAKING').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chaos-warning-banner')), findsNothing);

      // Major Version dropdowns (v5 -> v0)
      expect(
        find.textContaining('30-day device-local Recycle Bin'),
        findsNothing,
      );
      await _centerAndTap(
        tester,
        find.byKey(const Key('version-dropdown-v4')),
        realmScroll,
      );
      expect(
        find.textContaining('30-day device-local Recycle Bin'),
        findsOneWidget,
      );

      // Expand All toggles all major versions including v0
      await _centerAndTap(
        tester,
        find.byKey(const Key('toggle-all-versions')),
        realmScroll,
      );
      await tester.scrollUntilVisible(
        find.byKey(const Key('version-dropdown-v0')),
        250,
        scrollable: realmScroll,
      );
      expect(
        find.textContaining('Outbound Wi-Fi/hotspot socket reachability'),
        findsOneWidget,
      );
    },
  );

  testWidgets('Cyber Snake and Laser Defense run and clean up safely', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(const MaterialApp(home: AboutRealmPage()));
    await tester.pumpAndSettle();

    final realmScroll = find.byType(Scrollable).first;
    await tester.scrollUntilVisible(
      find.byKey(const Key('snake-play-btn')),
      250,
      scrollable: realmScroll,
    );
    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('snake-play-btn'))),
      alignment: 0.4,
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('snake-play-btn')));
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.text('PAUSE'), findsOneWidget);

    // Switch speeds smoothly while playing on narrow screen
    await tester.tap(find.byKey(const Key('snake-speed-classic')));
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tap(find.byKey(const Key('snake-speed-chill')));
    await tester.pump(const Duration(milliseconds: 50));

    // Tap D-Pad & board without overflow
    await Scrollable.ensureVisible(
      tester.element(find.byTooltip('Snake Up')),
      alignment: 0.4,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Snake Up'));
    await tester.pump(const Duration(milliseconds: 260));

    await tester.tap(find.byKey(const Key('snake-play-btn')));
    await tester.pumpAndSettle();
    expect(find.text('PLAY SNAKE'), findsOneWidget);

    // Switch to Laser Defense on wide viewport
    await Scrollable.ensureVisible(
      tester.element(find.text('Laser Defense')),
      alignment: 0.4,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Laser Defense'));
    await tester.pumpAndSettle();

    await Scrollable.ensureVisible(
      tester.element(find.byKey(const Key('laser-play-btn'))),
      alignment: 0.4,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('laser-play-btn')));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('PAUSE'), findsOneWidget);
  });

  test('ArcadeCommentary provides at least 300 distinct score-tiered cycling comments', () {
    expect(ArcadeCommentary.allComments.length, greaterThanOrEqualTo(300));
    expect(
      ArcadeCommentary.allComments.toSet().length,
      ArcadeCommentary.allComments.length,
    );

    expect(ArcadeCommentary.tierForScore(0), 0);
    expect(ArcadeCommentary.tierForScore(50), 1);
    expect(ArcadeCommentary.tierForScore(130), 2);
    expect(ArcadeCommentary.tierForScore(300), 3);
    expect(ArcadeCommentary.tierForScore(600), 4);

    final tier0Seen = <String>{};
    for (var i = 0; i < ArcadeCommentary.tier0Boot.length; i++) {
      tier0Seen.add(ArcadeCommentary.commentForScore(score: 10, step: i));
    }
    expect(tier0Seen.length, ArcadeCommentary.tier0Boot.length);

    final formatted = ArcadeCommentary.commentForScore(
      score: 350,
      step: 0,
      pointsAdded: 30,
      golden: true,
    );
    expect(formatted, startsWith('★ GOLDEN '));
    expect(formatted, endsWith(' (+30 pts)'));
  });
}
