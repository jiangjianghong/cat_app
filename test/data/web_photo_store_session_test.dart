@TestOn('browser')
library;

import 'dart:typed_data';

import 'package:cat_app/data/photo/pending_photo.dart';
import 'package:cat_app/data/photo/photo_store_web.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:idb_shim/idb_client_memory.dart';
import 'package:image/image.dart' as img;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('empty photo commit does not open blocked IndexedDB', () async {
    final factory = _BlockedIdbFactory();
    final store = WebPhotoStore(factory: factory);

    expect(await store.commit(const <PendingPhoto>[]), isEmpty);
    expect(factory.openCalls, 0);

    final photo = PendingPhoto(
      sourceName: 'photo.jpg',
      bytes: Uint8List.fromList([1, 2, 3]),
    );
    await expectLater(store.commit([photo]), throwsStateError);
    expect(factory.openCalls, 1);
  });

  test(
    'web rejects malformed logical paths even when those keys exist',
    () async {
      final factory = newIdbFactoryMemory();
      final store = WebPhotoStore(factory: factory);
      final bytes = Uint8List.fromList([1, 2, 3]);
      const validPath = 'photos/existing avatar_1.jpg';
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
      final db = await factory.open(
        'cat_app_photos',
        version: 1,
        onUpgradeNeeded: (event) {
          event.database.createObjectStore('photos');
        },
      );
      try {
        final seed = db.transaction('photos', idbModeReadWrite);
        for (final path in [validPath, ...invalidPaths]) {
          await seed.objectStore('photos').put(bytes, path);
        }
        await seed.completed;

        expect(await store.readBytes(validPath), bytes);
        for (final path in invalidPaths) {
          expect(await store.readBytes(path), isNull, reason: path);
        }
        await store.deleteMany([...invalidPaths, validPath]);

        final read = db.transaction('photos', idbModeReadOnly);
        expect(await read.objectStore('photos').getObject(validPath), isNull);
        for (final path in invalidPaths) {
          expect(
            await read.objectStore('photos').getObject(path),
            bytes,
            reason: path,
          );
        }
        await read.completed;
      } finally {
        db.close();
      }
    },
  );

  test(
    'web sweep keeps old references and session commits; later session clears orphan',
    () async {
      final factory = newIdbFactoryMemory();
      final photo = PendingPhoto(
        sourceName: 'avatar.jpg',
        bytes: Uint8List.fromList(
          img.encodeJpg(img.Image(width: 2, height: 2)),
        ),
      );
      final previousSession = WebPhotoStore(factory: factory);
      final oldPaths = await previousSession.commit([photo, photo]);
      final currentSession = WebPhotoStore(factory: factory);
      final freshPath = (await currentSession.commit([photo])).single;

      await currentSession.cleanOrphans({oldPaths.first});

      expect(await currentSession.readBytes(oldPaths.first), isNotNull);
      expect(await currentSession.readBytes(oldPaths.last), isNull);
      expect(await currentSession.readBytes(freshPath), isNotNull);

      final nextSession = WebPhotoStore(factory: factory);
      await nextSession.cleanOrphans({oldPaths.first});
      expect(await nextSession.readBytes(freshPath), isNull);
    },
  );

  test(
    'web explicit deletion still removes a protected session file',
    () async {
      final store = WebPhotoStore(factory: newIdbFactoryMemory());
      final photo = PendingPhoto(
        sourceName: 'avatar.jpg',
        bytes: Uint8List.fromList(
          img.encodeJpg(img.Image(width: 2, height: 2)),
        ),
      );
      final freshPath = (await store.commit([photo])).single;

      await store.delete(freshPath);

      expect(await store.readBytes(freshPath), isNull);
    },
  );
}

class _BlockedIdbFactory implements IdbFactory {
  int openCalls = 0;

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #open) openCalls++;
    throw StateError('IndexedDB is blocked');
  }
}
