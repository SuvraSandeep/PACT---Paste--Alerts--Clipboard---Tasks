import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/app/pact_app.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/shell/pact_shell.dart';
import 'package:pact/settings/appearance_settings.dart';

class _TestMemoryStore implements ItemStore {
  final items = <LocalItem>[];

  @override
  Future<LocalItem> createText(String body) async {
    final item = LocalItem(
      id: '${items.length + 1}',
      body: body,
      createdAt: DateTime.utc(2026),
      isPinned: false,
    );
    items.add(item);
    return item;
  }

  @override
  Future<bool> pasteTextIfAbsent(String body) async => false;

  @override
  Future<List<LocalItem>> listItems({String query = ''}) async => items
      .where(
        (item) =>
            query.isEmpty ||
            item.body.toLowerCase().contains(query.toLowerCase()),
      )
      .toList();

  @override
  Future<void> updateText(String id, String body) async {}

  @override
  Future<void> setPinned(String id, {required bool pinned}) async {
    final idx = items.indexWhere((element) => element.id == id);
    if (idx < 0) return;
    final old = items[idx];
    items[idx] = LocalItem(
      id: old.id,
      body: old.body,
      createdAt: old.createdAt,
      isPinned: pinned,
    );
  }

  @override
  Future<void> delete(String id) async {}

  @override
  Future<List<BinnedItem>> listBin({String query = ''}) async => [];

  @override
  Future<LocalItem> restoreFromBin(String id) async =>
      throw StateError('Missing');

  @override
  Future<int> restoreAllFromBin() async => 0;

  @override
  Future<void> deleteForever(String id) async {}

  @override
  Future<void> emptyBin() async {}

  @override
  Future<void> close() async {}
}

class _MemoryAppearance implements AppearanceStore {
  AppearanceSettings value = const AppearanceSettings();

  @override
  Future<AppearanceSettings> load() async => value;

  @override
  Future<void> save(AppearanceSettings settings) async {
    value = settings;
  }
}

void main() {
  testWidgets(
    'first-run tour is shown once, can be skipped, and stays dismissed',
    (tester) async {
      final store = _MemoryAppearance();
      final firstAppearance = AppearanceController(store);
      await firstAppearance.load();
      await tester.pumpWidget(
        MaterialApp(
          home: PactShell(
            openRepository: () async => _TestMemoryStore(),
            appearance: firstAppearance,
            enableFirstRunTour: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pact-first-run-tour')), findsOneWidget);
      await tester.tap(find.byKey(const Key('tour-skip')));
      await tester.pumpAndSettle();
      expect(store.value.tourSeen, isTrue);

      await tester.pumpWidget(const SizedBox.shrink());
      firstAppearance.dispose();
      final nextAppearance = AppearanceController(store);
      await nextAppearance.load();
      await tester.pumpWidget(
        MaterialApp(
          home: PactShell(
            openRepository: () async => _TestMemoryStore(),
            appearance: nextAppearance,
            enableFirstRunTour: true,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pact-first-run-tour')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      nextAppearance.dispose();
    },
  );

  testWidgets(
    'context help opens the current section and Help follows Settings',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        PactApp(
          openRepository: () async => _TestMemoryStore(),
          appearanceStore: _MemoryAppearance(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('section-help-button')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pact-help-panel')), findsOneWidget);
      expect(find.textContaining('Your thoughts get a home'), findsOneWidget);
      expect(find.byKey(const Key('sidebar-section-help')), findsOneWidget);
      expect(find.byKey(const Key('help-replay-tour')), findsOneWidget);
    },
  );

  testWidgets('Photos sidebar shows only photos and Notes restores notes', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = _TestMemoryStore();
    await store.createText('A note, not a photo');
    await tester.pumpWidget(
      PactApp(
        openRepository: () async => store,
        appearanceStore: _MemoryAppearance(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('A note, not a photo'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sidebar-view-photos')));
    await tester.pumpAndSettle();
    expect(find.text('A note, not a photo'), findsNothing);
    expect(find.textContaining('No photos yet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('this-device-tab')));
    await tester.pumpAndSettle();
    expect(find.text('A note, not a photo'), findsOneWidget);
  });

  testWidgets('Tapping the PACT mark returns to the home screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = _TestMemoryStore();
    await store.createText('Home note');
    await tester.pumpWidget(
      PactApp(
        openRepository: () async => store,
        appearanceStore: _MemoryAppearance(),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('sidebar-view-photos')));
    await tester.pumpAndSettle();
    expect(find.text('Home note'), findsNothing);
    await tester.tap(find.byKey(const Key('sidebar-section-help')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pact-help-panel')), findsOneWidget);

    await tester.tap(find.byKey(const Key('sidebar-brand-home')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pact-help-panel')), findsNothing);
    expect(find.text('Home note'), findsOneWidget);
  });

  testWidgets('Desktop sidebar collapses to 66px icon rail and expands back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = _TestMemoryStore();
    await store.createText('First note');

    await tester.pumpWidget(
      PactApp(
        openRepository: () async => store,
        appearanceStore: _MemoryAppearance(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('sidebar-collapse-btn')), findsOneWidget);
    expect(find.text('Pinned'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sidebar-collapse-btn')));
    await tester.pumpAndSettle();

    // Collapsed rail hides long text labels while keeping PACT icon & tooltips.
    expect(find.text('Pinned'), findsNothing);
    expect(find.byTooltip('Expand sidebar'), findsOneWidget);

    await tester.tap(find.byKey(const Key('sidebar-collapse-btn')));
    await tester.pumpAndSettle();
    expect(find.text('Pinned'), findsOneWidget);
  });

  testWidgets(
    'Phone layout uses slide-over drawer and FAB without top clutter',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = _TestMemoryStore();
      await store.createText('Phone sample note');

      await tester.pumpWidget(
        PactApp(
          openRepository: () async => store,
          appearanceStore: _MemoryAppearance(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('mobile-drawer-btn')), findsOneWidget);
      expect(find.byKey(const Key('new-note')), findsOneWidget);
      expect(find.text('Pinned'), findsNothing);

      await tester.tap(find.byKey(const Key('mobile-drawer-btn')));
      await tester.pumpAndSettle();
      expect(find.text('Pinned'), findsOneWidget);
      expect(find.text('Recycle Bin'), findsNothing);
      await tester.tap(find.byKey(const Key('sidebar-spaces-header')));
      await tester.pumpAndSettle();
      expect(find.text('Recycle Bin'), findsOneWidget);
    },
  );

  testWidgets('Folders and Spaces start closed and toggle independently', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1100, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      PactApp(
        openRepository: () async => _TestMemoryStore(),
        appearanceStore: _MemoryAppearance(),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sidebar-section-todo')), findsNothing);
    await tester.tap(find.byKey(const Key('sidebar-spaces-header')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sidebar-section-todo')), findsOneWidget);
    await tester.tap(find.byKey(const Key('sidebar-spaces-header')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('sidebar-section-todo')), findsNothing);
  });

  testWidgets(
    'All PACT themes apply palette colors cleanly to Shell and Cards',
    (tester) async {
      tester.view.physicalSize = const Size(1100, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = _TestMemoryStore();
      await store.createText('Theme check');
      final appearanceStore = _MemoryAppearance();

      await tester.pumpWidget(
        PactApp(
          openRepository: () async => store,
          appearanceStore: appearanceStore,
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byIcon(Icons.settings_outlined));
      await tester.pumpAndSettle();

      for (final themeChoice in [
        PactTheme.neon,
        PactTheme.forest,
        PactTheme.sunset,
        PactTheme.cyberpunk,
        PactTheme.light,
        PactTheme.dark,
      ]) {
        final tile = find.byKey(Key('theme-${themeChoice.name}'));
        await tester.ensureVisible(tile);
        await tester.pumpAndSettle();
        await tester.tap(tile);
        await tester.pumpAndSettle();

        final ctx = tester.element(find.byType(Scaffold).first);
        final palette = PactThemePalette.resolve(Theme.of(ctx));
        final brightness = Theme.of(ctx).brightness;
        final expected = PactThemePalette.of(themeChoice, brightness);
        expect(palette.sidebar, expected.sidebar);
        expect(palette.bg, expected.bg);
        expect(palette.card, expected.card);
        expect(palette.accent, expected.accent);
        expect(palette.secondaryAccent, expected.secondaryAccent);
        if (themeChoice == PactTheme.cyberpunk) {
          expect(Theme.of(ctx).colorScheme.primary, const Color(0xFF00F0FF));
          expect(Theme.of(ctx).colorScheme.secondary, const Color(0xFFD946EF));
          expect(palette.bg, const Color(0xFF030308));
        }
      }
    },
  );
}
