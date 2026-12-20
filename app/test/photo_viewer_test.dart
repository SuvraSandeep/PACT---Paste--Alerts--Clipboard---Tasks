import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/inbox/photo_viewer_page.dart';

class _ViewerRepository implements LocalItemRepository {
  bool binned = false;

  @override
  Future<List<PactCollection>> listCollections(
    String kind, {
    String? parentFolderId,
  }) async => const [
    PactCollection(id: 'topic-beach', name: 'Beach', kind: 'topic'),
  ];

  @override
  Future<void> movePhotoToBin(String id) async => binned = true;

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

LocalPhoto _photo() => LocalPhoto(
  id: 'fake-photo',
  name: 'IMG_0001.jpg',
  mimeType: 'image/jpeg',
  byteLength: 1,
  sha256Hex: 'fake',
  createdAt: DateTime.utc(2026),
  folderId: LocalItemRepository.inboxFolderId,
  topicIds: const ['topic-beach'],
  filePath: 'missing-fake-photo.jpg',
);

void main() {
  testWidgets('opened photo offers organize, scan for text, enhance, delete', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoViewerPage(repository: _ViewerRepository(), photo: _photo()),
      ),
    );
    await tester.pumpAndSettle();
    // The photo's topic is its name.
    expect(find.text('Beach'), findsOneWidget);
    expect(find.byKey(const Key('photo-organize')), findsOneWidget);
    expect(find.byKey(const Key('photo-scan-text')), findsOneWidget);
    expect(find.byKey(const Key('photo-enhance')), findsOneWidget);
    expect(find.byKey(const Key('photo-delete')), findsOneWidget);
    // Opening the missing file is real I/O, which needs real time to fail.
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 100)),
      );
      await tester.pump();
      if (find
          .text('Photo file is missing or damaged.')
          .evaluate()
          .isNotEmpty) {
        break;
      }
    }
    expect(find.text('Photo file is missing or damaged.'), findsOneWidget);
  });

  testWidgets('scan for text explains that it needs Android elsewhere', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await tester.pumpWidget(
      MaterialApp(
        home: PhotoViewerPage(repository: _ViewerRepository(), photo: _photo()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photo-scan-text')));
    await tester.pumpAndSettle();
    expect(find.textContaining('works on Android'), findsOneWidget);
  });

  testWidgets('delete asks first and then moves the photo to the Bin', (
    tester,
  ) async {
    final repository = _ViewerRepository();
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.push<void>(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    PhotoViewerPage(repository: repository, photo: _photo()),
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photo-delete')));
    await tester.pumpAndSettle();
    expect(find.text('Move photo to Recycle Bin?'), findsOneWidget);
    expect(repository.binned, isFalse);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(repository.binned, isFalse);

    await tester.tap(find.byKey(const Key('photo-delete')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('photo-delete-confirm')));
    await tester.pumpAndSettle();
    expect(repository.binned, isTrue);
  });
}
