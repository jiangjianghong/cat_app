import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cat_app/data/photo/photo_store_io.dart';
import 'package:cat_app/data/photo/pending_photo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory documents;
  late PendingPhoto photo;

  setUp(() async {
    documents = await Directory.systemTemp.createTemp('cat-photo-session-');
    photo = PendingPhoto(
      sourceName: 'avatar.jpg',
      bytes: Uint8List.fromList(img.encodeJpg(img.Image(width: 2, height: 2))),
    );
  });

  tearDown(() async {
    await documents.delete(recursive: true);
  });

  LocalPhotoStore openStore() =>
      LocalPhotoStore(documentsDirectory: () async => documents);

  Future<File> seedOldFile(String name) async {
    final file = File(p.join(documents.path, 'photos', name));
    await file.parent.create(recursive: true);
    await file.writeAsBytes(photo.bytes, flush: true);
    return file;
  }

  test('read and delete reject paths outside one logical photo file', () async {
    final appDocuments = Directory(p.join(documents.path, 'app-documents'));
    final photoDirectory = Directory(p.join(appDocuments.path, 'photos'));
    await photoDirectory.create(recursive: true);
    final valid = File(p.join(photoDirectory.path, 'existing avatar_1.jpg'));
    final outside = File(p.join(documents.path, 'private.txt'));
    final private = File(p.join(appDocuments.path, 'private.txt'));
    final nested = File(p.join(photoDirectory.path, 'nested', 'private.txt'));
    await nested.parent.create();
    for (final file in [valid, outside, private, nested]) {
      await file.writeAsBytes(photo.bytes, flush: true);
    }
    final store = LocalPhotoStore(documentsDirectory: () async => appDocuments);
    final invalidPaths = <String>[
      '',
      '.',
      '..',
      'photos',
      'photos/',
      'photos/.',
      'photos/..',
      'private.txt',
      '../private.txt',
      'photos/../private.txt',
      'photos/./existing avatar_1.jpg',
      'photos/nested/private.txt',
      r'photos\existing avatar_1.jpg',
      r'photos/..\private.txt',
      outside.path,
      '/photos/existing avatar_1.jpg',
      r'C:\photos\existing avatar_1.jpg',
      'photos/file:stream',
      'photos/name?.jpg',
      'photos/name*.jpg',
      'photos/existing avatar_1.jpg ',
      'photos/existing avatar_1.jpg.',
      'photos/CON',
      'photos/nul.jpg',
      'photos/COM1.jpg',
      'photos/invalid\u0000.jpg',
    ];

    expect(await store.readBytes('photos/existing avatar_1.jpg'), photo.bytes);
    for (final path in invalidPaths) {
      expect(await store.readBytes(path), isNull, reason: path);
    }
    await store.deleteMany(invalidPaths);
    for (final file in [valid, outside, private, nested]) {
      expect(await file.exists(), isTrue, reason: file.path);
    }

    await store.deleteMany([...invalidPaths, 'photos/existing avatar_1.jpg']);
    expect(await valid.exists(), isFalse);
    for (final file in [outside, private, nested]) {
      expect(await file.exists(), isTrue, reason: file.path);
    }
  });

  test(
    'startup sweep keeps old references and new commits, removes old orphans',
    () async {
      final referenced = await seedOldFile('referenced.jpg');
      final orphan = await seedOldFile('orphan.jpg');
      final store = openStore();
      final freshPath = (await store.commit([photo])).single;

      await store.cleanOrphans({'photos/referenced.jpg'});

      expect(await referenced.exists(), isTrue);
      expect(await orphan.exists(), isFalse);
      expect(await store.readBytes(freshPath), isNotNull);
    },
  );

  test(
    'an explicit delete still removes a protected current-session file',
    () async {
      final store = openStore();
      final freshPath = (await store.commit([photo])).single;

      await store.delete(freshPath);

      expect(await store.readBytes(freshPath), isNull);
    },
  );

  test(
    'a later store session can remove the previous session orphan',
    () async {
      final firstSession = openStore();
      final orphanPath = (await firstSession.commit([photo])).single;
      await firstSession.cleanOrphans({});
      expect(await firstSession.readBytes(orphanPath), isNotNull);

      final nextSession = openStore();
      await nextSession.cleanOrphans({});

      expect(await nextSession.readBytes(orphanPath), isNull);
    },
  );

  test(
    'a commit during a suspended stale-snapshot sweep remains readable',
    () async {
      final oldOrphan = await seedOldFile('old-orphan.jpg');
      final directoryRequested = Completer<void>();
      final releaseSweepDirectory = Completer<Directory>();
      var requests = 0;
      final store = LocalPhotoStore(
        documentsDirectory: () {
          if (requests++ == 0) {
            directoryRequested.complete();
            return releaseSweepDirectory.future;
          }
          return Future.value(documents);
        },
      );

      final sweep = store.cleanOrphans({});
      await directoryRequested.future;
      final freshPath = (await store.commit([photo])).single;
      releaseSweepDirectory.complete(documents);
      await sweep;

      expect(await store.readBytes(freshPath), isNotNull);
      expect(await oldOrphan.exists(), isFalse);
    },
  );
}
