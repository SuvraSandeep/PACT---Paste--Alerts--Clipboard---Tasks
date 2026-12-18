import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/features/vault/private_vault.dart';
import 'package:pact/features/vault/vault_panel.dart';

class FakeVaultStore implements PrivateVaultStore {
  List<VaultItem> saved = [];
  bool unlocked = false;
  bool failSave = false;
  int lockCalls = 0;
  bool secure = false;
  bool failSecure = false;

  @override
  Future<bool> available() async => true;

  @override
  Future<List<VaultItem>> unlock() async {
    unlocked = true;
    return saved;
  }

  @override
  Future<void> save(List<VaultItem> items) async {
    if (failSave) throw StateError('disk failure');
    saved = items;
  }

  @override
  Future<void> lock() async {
    unlocked = false;
    lockCalls++;
  }

  @override
  Future<void> secureScreen(bool enabled) async {
    if (enabled && failSecure) throw StateError('screen protection failed');
    secure = enabled;
  }
}

void main() {
  testWidgets('screen protection failure prevents vault unlock', (
    tester,
  ) async {
    final store = FakeVaultStore()..failSecure = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VaultPanel(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Unlock vault'), findsNothing);
    expect(
      find.textContaining('Could not protect this screen'),
      findsOneWidget,
    );
  });

  testWidgets('vault keeps items behind unlock and locks on background', (
    tester,
  ) async {
    final store = FakeVaultStore();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VaultPanel(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Locked. Use your fingerprint or phone screen lock to open.'),
      findsOneWidget,
    );
    expect(store.secure, isTrue);
    await tester.tap(find.text('Unlock vault'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add private item'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Title *'),
      'Fake account',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'Password'),
      'fake-secret',
    );
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.saved.single.title, 'Fake account');
    expect(find.text('fake-secret'), findsNothing);
    final dynamic panelState = tester.state(find.byType(VaultPanel));
    panelState.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pumpAndSettle();
    expect(find.text('Fake account'), findsNothing);
    expect(store.lockCalls, greaterThan(0));
  });

  testWidgets('failed save preserves previous ciphertext and locks view', (
    tester,
  ) async {
    final store = FakeVaultStore()..failSave = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(body: VaultPanel(store: store)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Unlock vault'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Add private item'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.widgetWithText(TextField, 'Title *'),
      'Fake account',
    );
    await tester.ensureVisible(find.text('Save'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.saved, isEmpty);
    expect(find.textContaining('Could not save'), findsOneWidget);
    expect(find.text('Unlock vault'), findsOneWidget);
  });
}
