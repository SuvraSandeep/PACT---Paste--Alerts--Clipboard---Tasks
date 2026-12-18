import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pact/features/inbox/txt_file_service.dart';
import 'package:pact/settings/appearance_settings.dart';

class _MemoryAppearanceStore implements AppearanceStore {
  AppearanceSettings value = const AppearanceSettings();

  @override
  Future<AppearanceSettings> load() async => value;

  @override
  Future<void> save(AppearanceSettings settings) async {
    value = settings;
  }
}

void main() {
  test('appearance settings recover after an interrupted replace', () async {
    final directory = await Directory.systemTemp.createTemp('pact-appearance-');
    try {
      final store = FileAppearanceStore(directory: directory);
      await store.save(const AppearanceSettings(theme: PactTheme.forest));
      await store.save(const AppearanceSettings(theme: PactTheme.neon));
      final primary = File(
        '${directory.path}${Platform.pathSeparator}appearance.json',
      );
      final backup = File('${primary.path}.bak');
      expect((await store.load()).theme, PactTheme.neon);
      await primary.delete();
      expect((await store.load()).theme, PactTheme.forest);
      await primary.writeAsString('{broken');
      expect((await store.load()).theme, PactTheme.forest);
      expect(await backup.exists(), isTrue);
    } finally {
      await directory.delete(recursive: true);
    }
  });

  test('theme and alignment choices load and persist independently', () async {
    final store = _MemoryAppearanceStore();
    final first = AppearanceController(store);
    await first.load();
    expect(first.settings.theme, PactTheme.dark);
    await first.setTheme(PactTheme.cyberpunk);
    await first.setAlignment(PactTextAlignment.center);
    final second = AppearanceController(store);
    await second.load();
    expect(second.settings.theme, PactTheme.cyberpunk);
    expect(second.settings.alignment, PactTextAlignment.center);
    expect(second.settings.alignment.textAlign.name, 'center');
    first.dispose();
    second.dispose();
  });

  test(
    'UTF-8 .txt decoding preserves content and rejects bad or large files',
    () {
      expect(
        TxtFileCodec.decode(
          Uint8List.fromList([0xef, 0xbb, 0xbf, 72, 105, 10]),
        ),
        'Hi\n',
      );
      expect(
        TxtFileCodec.decode(TxtFileCodec.encode('Hello\r\nworld')),
        'Hello\r\nworld',
      );
      expect(
        () => TxtFileCodec.decode(Uint8List.fromList([0xff])),
        throwsFormatException,
      );
      expect(
        () => TxtFileCodec.decode(Uint8List(TxtFileCodec.maxBytes + 1)),
        throwsFormatException,
      );
      expect(TxtFileCodec.safeName('draft'), 'draft.txt');
      expect(TxtFileCodec.safeName('../folder/idea.TXT'), 'idea.txt');
    },
  );
}
