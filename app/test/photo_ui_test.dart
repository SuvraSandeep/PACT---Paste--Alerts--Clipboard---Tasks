import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pact/data/local_item_repository.dart';
import 'package:pact/features/inbox/note_organizer_sheet.dart';
import 'package:pact/features/inbox/recycle_bin_panel.dart';

LocalPhoto _photo({
  String id = 'photo-1',
  String name = 'IMG_0001.jpg',
  List<String> topicIds = const [],
  DateTime? deletedAt,
}) => LocalPhoto(
  id: id,
  name: name,
  mimeType: 'image/jpeg',
  byteLength: 1,
  sha256Hex: 'fake-$id',
  createdAt: DateTime.utc(2026),
  deletedAt: deletedAt,
  folderId: LocalItemRepository.inboxFolderId,
  topicIds: topicIds,
  filePath: 'missing-$id.jpg',
);

const _topic = PactCollection(id: 'topic-beach', name: 'Beach', kind: 'topic');

class _BinRepository implements LocalItemRepository {
  _BinRepository(this.photos);

  List<LocalPhoto> photos;
  int emptied = 0;
  int restoredAll = 0;

  @override
  Future<List<BinnedItem>> listBin({String query = ''}) async => const [];

  @override
  Future<List<LocalPhoto>> listPhotos({
    String query = '',
    String? folderId,
    String? topicId,
    String? noteId,
    bool inBin = false,
    bool allowLocked = false,
  }) async => inBin ? photos : const [];

  @override
  Future<List<PactCollection>> listCollections(
    String kind, {
    String? parentFolderId,
  }) async => kind == 'topic' ? const [_topic] : const [];

  @override
  Future<void> emptyBin() async {
    emptied++;
    photos = const [];
  }

  @override
  Future<int> restoreAllFromBin() async {
    restoredAll++;
    final count = photos.length;
    photos = const [];
    return count;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _OrganizerRepository implements LocalItemRepository {
  _OrganizerRepository({this.failWith});

  final StateError? failWith;
  String? savedFolder;
  String? savedName;

  @override
  Future<List<PactCollection>> listCollections(
    String kind, {
    String? parentFolderId,
  }) async => kind == 'folder'
      ? const [
          PactCollection(id: 'inbox', name: 'Inbox', kind: 'folder'),
          PactCollection(id: 'work', name: 'Work', kind: 'folder'),
        ]
      : const [_topic];

  @override
  Future<LocalPhoto> organizePhotoNamed(
    String id, {
    required String folderId,
    required String name,
  }) async {
    if (failWith != null) throw failWith!;
    savedFolder = folderId;
    savedName = name;
    return _photo(id: 'moved-photo', topicIds: const ['topic-beach']);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final binned = DateTime.now().toUtc();

  testWidgets('Recycle Bin menu works when only photos are binned', (
    tester,
  ) async {
    final repository = _BinRepository([
      _photo(topicIds: const ['topic-beach'], deletedAt: binned),
      _photo(id: 'photo-2', name: 'IMG_0002.jpg', deletedAt: binned),
    ]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RecycleBinPanel(openRepository: () async => repository),
        ),
      ),
    );
    await tester.pumpAndSettle();
    // The topic is the photo's name; photos without one show the file name.
    expect(find.text('Beach'), findsOneWidget);
    expect(find.text('IMG_0002.jpg'), findsOneWidget);

    await tester.tap(find.byTooltip('Recycle Bin actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Empty Bin'));
    await tester.pumpAndSettle();
    expect(find.text('Empty Recycle Bin?'), findsOneWidget);
    expect(repository.emptied, 0);
    await tester.tap(find.widgetWithText(FilledButton, 'Empty Bin'));
    await tester.pumpAndSettle();

    expect(repository.emptied, 1);
    expect(find.text('Recycle Bin is empty.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Restore all in the Bin brings photos back', (tester) async {
    final repository = _BinRepository([_photo(deletedAt: binned)]);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RecycleBinPanel(openRepository: () async => repository),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Recycle Bin actions'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Restore all'));
    await tester.pumpAndSettle();
    expect(repository.restoredAll, 1);
    expect(find.textContaining('Restored 1 item'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('photo organizer saves the folder and the name', (tester) async {
    final repository = _OrganizerRepository();
    LocalPhoto? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showPhotoOrganizer(
              context,
              repository,
              _photo(topicIds: const ['topic-beach']),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final field = tester.widget<TextField>(
      find.byKey(const Key('photo-organizer-name')),
    );
    expect(field.controller!.text, 'Beach');

    await tester.tap(find.byKey(const Key('photo-organizer-folder-work')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('photo-organizer-name')),
      'Sunset',
    );
    await tester.tap(find.byKey(const Key('photo-organizer-save')));
    await tester.pumpAndSettle();

    expect(repository.savedFolder, 'work');
    expect(repository.savedName, 'Sunset');
    expect(result?.id, 'moved-photo');
  });

  testWidgets('photo organizer explains a name that is already used', (
    tester,
  ) async {
    final repository = _OrganizerRepository(
      failWith: StateError('The name "Sunset" is already used.'),
    );
    LocalPhoto? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await showPhotoOrganizer(
              context,
              repository,
              _photo(),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('photo-organizer-name')),
      'Sunset',
    );
    await tester.tap(find.byKey(const Key('photo-organizer-save')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('photo-organizer-error')), findsOneWidget);
    expect(find.textContaining('already used'), findsOneWidget);
    // The sheet stays open so the name can be changed.
    expect(find.byKey(const Key('photo-organizer-name')), findsOneWidget);
    expect(result, isNull);
  });
}
