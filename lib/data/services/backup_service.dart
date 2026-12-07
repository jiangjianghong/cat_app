import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:image/image.dart' as img;
import 'package:uuid/uuid.dart';

import '../db/database.dart';
import '../models/enums.dart';
import '../models/record_type.dart';
import '../photo/photo_store.dart';

/// Safety limits for portable backups. Tests may inject smaller limits.
class BackupLimits {
  const BackupLimits({
    this.maxArchiveBytes = 64 * 1024 * 1024,
    this.maxCats = 1000,
    this.maxRows = 100000,
    this.maxPhotos = 1000,
    this.maxPhotoBytes = 8 * 1024 * 1024,
    this.maxTotalPhotoBytes = 40 * 1024 * 1024,
    this.maxPhotoPixels = 16000000,
  });
  final int maxArchiveBytes;
  final int maxCats;
  final int maxRows;
  final int maxPhotos;
  final int maxPhotoBytes;
  final int maxTotalPhotoBytes;
  final int maxPhotoPixels;
}

class BackupException implements Exception {
  const BackupException(this.message, {this.cause});
  final String message;
  final Object? cause;
  @override
  String toString() => message;
}

class BackupSummary {
  const BackupSummary({
    required this.catCount,
    required this.recordCount,
    required this.tileCount,
    required this.reminderRuleCount,
    required this.photoCount,
    required this.totalPhotoBytes,
  });
  final int catCount;
  final int recordCount;
  final int tileCount;
  final int reminderRuleCount;
  final int photoCount;
  final int totalPhotoBytes;
}

class BackupImportResult {
  BackupImportResult({required this.summary, required List<String> catIds})
    : catIds = List<String>.unmodifiable(catIds);
  final BackupSummary summary;
  final List<String> catIds;
}

/// Versioned JSON export and non-destructive merge import for local data.
/// Import always creates new row identities and new photo paths.
/// Imported photos follow PhotoStore's normal image normalization policy.
class BackupService {
  BackupService(
    this._db,
    this._photos, {
    this.limits = const BackupLimits(),
    DateTime Function()? now,
    String Function()? newId,
  }) : _now = now ?? DateTime.now,
       _newId = newId ?? _uuid;

  static const String format = 'cat_app_backup';
  static const int schemaVersion = 1;
  final AppDatabase _db;
  final PhotoStore _photos;
  final BackupLimits limits;
  final DateTime Function() _now;
  final String Function() _newId;
  static String _uuid() => const Uuid().v4();

  Future<String> exportJson() async {
    try {
      final archive = await _db.transaction(() async {
        var total = 0;
        final catCountResult = await _db
            .customSelect(
              'SELECT COUNT(*) AS total FROM cats WHERE deleted_at IS NULL',
            )
            .getSingle();
        final catCount = catCountResult.read<int>('total');
        total += catCount;
        _check(catCount <= limits.maxCats, '猫咪数量超过备份上限');
        _check(total <= limits.maxRows, '数据行数超过备份上限');
        for (final table in ['records', 'tiles', 'reminder_rules']) {
          final result = await _db
              .customSelect(
                'SELECT COUNT(*) AS total FROM $table t '
                'INNER JOIN cats c ON c.id = t.cat_id AND c.deleted_at IS NULL '
                'WHERE t.deleted_at IS NULL',
              )
              .getSingle();
          final count = result.read<int>('total');
          total += count;
          _check(total <= limits.maxRows, '数据行数超过备份上限');
        }
        final cats =
            await (_db.select(_db.cats)
                  ..where((row) => row.deletedAt.isNull())
                  ..orderBy([(row) => OrderingTerm.asc(row.id)]))
                .get();
        final aliveCatIds = <String>{for (final cat in cats) cat.id};
        final records =
            (await (_db.select(_db.records)
                      ..where((row) => row.deletedAt.isNull())
                      ..orderBy([(row) => OrderingTerm.asc(row.id)]))
                    .get())
                .where((row) => aliveCatIds.contains(row.catId))
                .toList();
        final tiles =
            (await (_db.select(_db.tiles)
                      ..where((row) => row.deletedAt.isNull())
                      ..orderBy([(row) => OrderingTerm.asc(row.id)]))
                    .get())
                .where((row) => aliveCatIds.contains(row.catId))
                .toList();
        final rules =
            (await (_db.select(_db.reminderRules)
                      ..where((row) => row.deletedAt.isNull())
                      ..orderBy([(row) => OrderingTerm.asc(row.id)]))
                    .get())
                .where((row) => aliveCatIds.contains(row.catId))
                .toList();
        return <String, Object?>{
          'format': format,
          'schemaVersion': schemaVersion,
          'exportedAt': _now().millisecondsSinceEpoch,
          'cats': cats.map((row) => row.toJson()).toList(),
          'records': records.map((row) => row.toJson()).toList(),
          'tiles': tiles.map((row) => row.toJson()).toList(),
          'reminder_rules': rules.map((row) => row.toJson()).toList(),
          'photos': <Object?>[],
        };
      });

      // Check database values before calling PhotoStore with a stored path.
      final snapshot = _parse(archive, includePhotos: false);
      final photoRows = <Map<String, String>>[];
      var totalPhotoBytes = 0;
      for (final path in snapshot.references.toList()..sort()) {
        final bytes = await _photos.readBytes(path);
        _check(bytes != null, '备份失败：缺少照片 $path，请恢复照片后重试');
        totalPhotoBytes += bytes!.length;
        _check(totalPhotoBytes <= limits.maxTotalPhotoBytes, '照片总大小超过备份上限');
        _validatePhoto(bytes, path);
        photoRows.add({'path': path, 'base64': base64Encode(bytes)});
      }
      archive['photos'] = photoRows;
      final source = jsonEncode(archive);
      _checkArchiveSize(source);
      return source;
    } on BackupException {
      rethrow;
    } catch (error) {
      throw BackupException('无法导出备份，请重试；本地数据未更改', cause: error);
    }
  }

  /// Performs complete validation without touching the database or photos.
  BackupSummary inspectJson(String source) => _decode(source).summary;

  /// Adds the archive as new cats. Existing rows are never updated or deleted.
  Future<BackupImportResult> importJson(String source) async {
    final archive = _decode(source);
    final committedPaths = <String>[];
    try {
      final importedPhotoPaths = <String, String>{};
      for (final entry in archive.photos.entries) {
        // One-at-a-time writes make completed paths available for compensation.
        final paths = await _photos.commit([
          PendingPhoto(sourceName: entry.key.substring(7), bytes: entry.value),
        ]);
        committedPaths.addAll(paths);
        _check(paths.length == 1, '照片存储返回了错误的路径数量');
        final path = paths.single;
        _validatePhotoPath(path);
        _check(
          !archive.references.contains(path) &&
              !importedPhotoPaths.containsValue(path),
          '照片存储未生成新的独立路径',
        );
        importedPhotoPaths[entry.key] = path;
      }

      final importedCatIds = await _db.transaction(() async {
        final usedIds = <String>{};
        for (final table in ['cats', 'records', 'tiles', 'reminder_rules']) {
          final rows = await _db.customSelect('SELECT id FROM $table').get();
          usedIds.addAll(rows.map((row) => row.read<String>('id')));
        }
        usedIds.addAll(archive.allIds);
        String nextId() {
          for (var attempt = 0; attempt < 100; attempt++) {
            final id = _newId();
            _validateId(id);
            if (usedIds.add(id)) return id;
          }
          throw const BackupException('无法生成新的数据标识，请重试');
        }

        final maxOrder = _db.cats.sortOrder.max();
        final orderRow = await (_db.selectOnly(
          _db.cats,
        )..addColumns([maxOrder])).getSingle();
        var nextSortOrder = (orderRow.read(maxOrder) ?? -1) + 1;
        _check(
          nextSortOrder >= 0 &&
              nextSortOrder + archive.cats.length <= 0x7fffffff,
          '猫咪排序超出可导入范围',
        );
        final cats = [...archive.cats]
          ..sort((a, b) {
            final order = a.sortOrder.compareTo(b.sortOrder);
            return order == 0 ? a.id.compareTo(b.id) : order;
          });
        final catIdMap = <String, String>{};
        for (final cat in cats) {
          final newId = nextId();
          catIdMap[cat.id] = newId;
          final avatarPath = cat.avatarPath == null
              ? null
              : importedPhotoPaths[cat.avatarPath];
          _check(cat.avatarPath == null || avatarPath != null, '备份缺少猫咪头像');
          await _db
              .into(_db.cats)
              .insert(
                cat
                    .copyWith(
                      id: newId,
                      sortOrder: nextSortOrder++,
                      avatarPath: Value(avatarPath),
                    )
                    .toCompanion(false),
              );
        }
        for (final record in archive.records) {
          final paths = _recordPaths(record.photoPaths);
          final mappedPaths = paths
              .map((path) => importedPhotoPaths[path])
              .toList();
          _check(mappedPaths.every((path) => path != null), '备份缺少记录照片');
          await _db
              .into(_db.records)
              .insert(
                record
                    .copyWith(
                      id: nextId(),
                      catId: catIdMap[record.catId]!,
                      photoPaths: Value(
                        record.photoPaths == null
                            ? null
                            : jsonEncode(mappedPaths.cast<String>()),
                      ),
                    )
                    .toCompanion(false),
              );
        }
        for (final tile in archive.tiles) {
          await _db
              .into(_db.tiles)
              .insert(
                tile
                    .copyWith(id: nextId(), catId: catIdMap[tile.catId]!)
                    .toCompanion(false),
              );
        }
        for (final rule in archive.rules) {
          await _db
              .into(_db.reminderRules)
              .insert(
                rule
                    .copyWith(id: nextId(), catId: catIdMap[rule.catId]!)
                    .toCompanion(false),
              );
        }
        return catIdMap.values.toList();
      });
      return BackupImportResult(
        summary: archive.summary,
        catIds: importedCatIds,
      );
    } catch (error) {
      for (final path in committedPaths.toSet()) {
        try {
          await _photos.delete(path);
        } catch (_) {
          // Continue compensating; a later orphan sweep can retry failures.
        }
      }
      if (error is BackupException) rethrow;
      throw BackupException('导入失败，原有数据未更改；请重试', cause: error);
    }
  }

  _Archive _decode(String source) {
    _checkArchiveSize(source);
    try {
      _checkJsonDepth(source);
      return _parse(_object(jsonDecode(source), '备份'));
    } on BackupException {
      rethrow;
    } catch (error) {
      throw BackupException('备份文件损坏或不是有效的 JSON', cause: error);
    }
  }

  void _checkArchiveSize(String source) {
    _check(
      source.length <= limits.maxArchiveBytes &&
          utf8.encode(source).length <= limits.maxArchiveBytes,
      '备份文件超过大小上限',
    );
  }

  _Archive _parse(Map<String, Object?> root, {bool includePhotos = true}) {
    _check(root['format'] == format, '这不是猫咪档案备份文件');
    final version = root['schemaVersion'];
    _check(version is int, '备份版本无效');
    _check(
      version == schemaVersion,
      version is int && version > schemaVersion
          ? '备份来自较新版本，请更新应用后导入'
          : '不支持此备份版本',
    );
    _fields(root, _rootFields, '备份');
    _timestamp(root['exportedAt'], '导出时间');

    final catRows = _rows(root['cats'], '猫咪');
    final recordRows = _rows(root['records'], '记录');
    final tileRows = _rows(root['tiles'], '磁贴');
    final ruleRows = _rows(root['reminder_rules'], '提醒规则');
    _check(catRows.length <= limits.maxCats, '猫咪数量超过备份上限');
    _check(
      catRows.length + recordRows.length + tileRows.length + ruleRows.length <=
          limits.maxRows,
      '数据行数超过备份上限',
    );

    final allIds = <String>{};
    void validateSync(
      Map<String, Object?> row,
      Set<String> fields,
      String label,
    ) {
      _fields(row, fields, label);
      final id = _string(row['id'], '$label标识', max: 128);
      _validateId(id);
      _check(allIds.add(id), '备份包含重复的数据标识：$id');
      _timestamp(row['createdAt'], '$label创建时间');
      _timestamp(row['updatedAt'], '$label更新时间');
      _check(row['deletedAt'] == null, '备份不能包含已删除的数据');
    }

    final references = <String>{};
    final cats = <Cat>[];
    final catIds = <String>{};
    final today = _now().toLocal();
    final todayEnd = DateTime(
      today.year,
      today.month,
      today.day + 1,
    ).millisecondsSinceEpoch;
    for (final row in catRows) {
      validateSync(row, _catFields, '猫咪');
      final name = _string(row['name'], '猫咪名字', max: 256);
      _check(name.trim().isNotEmpty && name == name.trim(), '猫咪名字不能为空或带首尾空白');
      final avatarPath = _optionalString(row['avatarPath'], '头像路径', max: 256);
      if (avatarPath != null) {
        _validatePhotoPath(avatarPath);
        references.add(avatarPath);
      }
      final birthday = _optionalTimestamp(row['birthday'], '生日');
      final adopted = _optionalTimestamp(row['adoptedAt'], '领养日期');
      _check(
        (birthday == null || birthday < todayEnd) &&
            (adopted == null || adopted < todayEnd),
        '生日或领养日期不能晚于今天',
      );
      _check(
        birthday == null || adopted == null || adopted >= birthday,
        '领养日期不能早于生日',
      );
      final genderName = _string(row['gender'], '性别');
      _check(Gender.values.any((value) => value.name == genderName), '猫咪性别无效');
      cats.add(
        Cat(
          id: row['id']! as String,
          name: name,
          avatarPath: avatarPath,
          birthday: birthday,
          adoptedAt: adopted,
          gender: Gender.values.byName(genderName),
          breed: _optionalString(row['breed'], '品种', max: 256),
          isNeutered: _boolean(row['isNeutered'], '绝育状态'),
          themeColorIndex: _integer(row['themeColorIndex'], '主题颜色', max: 5),
          sortOrder: _integer(row['sortOrder'], '猫咪排序'),
          createdAt: row['createdAt']! as int,
          updatedAt: row['updatedAt']! as int,
        ),
      );
      catIds.add(row['id']! as String);
    }

    String owner(Map<String, Object?> row) {
      final id = _string(row['catId'], '关联猫咪标识', max: 128);
      _check(catIds.contains(id), '备份中有关联不到猫咪的数据：$id');
      return id;
    }

    final records = <CatRecord>[];
    for (final row in recordRows) {
      validateSync(row, _recordFields, '记录');
      final catId = owner(row);
      final type = _recordType(row['type']);
      final numValue = row['numValue'];
      _check(
        numValue == null || (numValue is num && numValue.isFinite),
        '记录数值无效',
      );
      _check(
        type.numeric == null ? numValue == null : numValue != null,
        '记录数值字段与记录类型不匹配',
      );
      if (type.numeric != null) {
        final numericValue = numValue as num;
        _check(
          numericValue >= type.numeric!.min &&
              numericValue <= type.numeric!.max,
          '记录数值超出${type.label}范围',
        );
      }
      final extra = _optionalString(row['extraJson'], '记录附加信息', max: 65536);
      _validateExtra(extra);
      final photoPaths = _optionalString(
        row['photoPaths'],
        '记录照片列表',
        max: 65536,
      );
      references.addAll(_recordPaths(photoPaths));
      records.add(
        CatRecord(
          id: row['id']! as String,
          catId: catId,
          type: type.storageKey,
          occurredAt: _recordTimestamp(row['occurredAt'], _now()),
          numValue: (numValue as num?)?.toDouble(),
          textValue: _optionalString(row['textValue'], '记录文字', max: 65536),
          extraJson: extra,
          photoPaths: photoPaths,
          createdAt: row['createdAt']! as int,
          updatedAt: row['updatedAt']! as int,
        ),
      );
    }

    final tiles = <Tile>[];
    final tileKeys = <String>{};
    final tileOrders = <String>{};
    final slots = <String, int>{};
    for (final row in tileRows) {
      validateSync(row, _tileFields, '磁贴');
      final catId = owner(row);
      final type = _recordType(row['recordType']);
      _check(tileKeys.add('$catId/${type.storageKey}'), '同一只猫包含重复类型磁贴');
      final sizeName = _string(row['size'], '磁贴尺寸');
      _check(TileSize.values.any((value) => value.name == sizeName), '磁贴尺寸无效');
      final size = TileSize.values.byName(sizeName);
      final order = _integer(row['sortOrder'], '磁贴排序');
      _check(tileOrders.add('$catId/$order'), '同一只猫包含重复磁贴排序');
      slots[catId] = (slots[catId] ?? 0) + size.slots;
      _check(slots[catId]! <= 8, '猫咪磁贴容量超过 8 格');
      tiles.add(
        Tile(
          id: row['id']! as String,
          catId: catId,
          recordType: type.storageKey,
          size: size,
          sortOrder: order,
          createdAt: row['createdAt']! as int,
          updatedAt: row['updatedAt']! as int,
        ),
      );
    }

    final rules = <ReminderRule>[];
    final ruleKeys = <String>{};
    for (final row in ruleRows) {
      validateSync(row, _ruleFields, '提醒规则');
      final catId = owner(row);
      final type = _recordType(row['recordType']);
      _check(type.display == TileDisplayKind.schedule, '数值类型不能包含周期提醒规则');
      _check(ruleKeys.add('$catId/${type.storageKey}'), '同一只猫包含重复类型提醒规则');
      final interval = _integer(row['intervalDays'], '提醒周期', min: 1, max: 3650);
      rules.add(
        ReminderRule(
          id: row['id']! as String,
          catId: catId,
          recordType: type.storageKey,
          intervalDays: interval,
          advanceDays: _integer(row['advanceDays'], '提前天数', max: interval),
          enabled: _boolean(row['enabled'], '提醒启用状态'),
          createdAt: row['createdAt']! as int,
          updatedAt: row['updatedAt']! as int,
        ),
      );
    }

    _check(references.length <= limits.maxPhotos, '照片数量超过备份上限');
    final photos = <String, Uint8List>{};
    var totalPhotoBytes = 0;
    if (includePhotos) {
      final photoRows = _rows(root['photos'], '照片');
      _check(photoRows.length <= limits.maxPhotos, '照片数量超过备份上限');
      for (final row in photoRows) {
        _fields(row, {'path', 'base64'}, '照片');
        final path = _string(row['path'], '照片路径', max: 256);
        _validatePhotoPath(path);
        _check(!photos.containsKey(path), '备份包含重复照片路径：$path');
        _check(references.contains(path), '备份包含未被引用的照片：$path');
        final maxEncoded = ((limits.maxPhotoBytes + 2) ~/ 3) * 4;
        final encoded = _string(row['base64'], '照片数据', max: maxEncoded);
        _check(
          encoded.length % 4 == 0 &&
              RegExp(r'^[A-Za-z0-9+/]*={0,2}$').hasMatch(encoded),
          '照片编码损坏：$path',
        );
        Uint8List bytes;
        try {
          bytes = base64Decode(encoded);
        } catch (_) {
          throw BackupException('照片编码损坏：$path');
        }
        _check(base64Encode(bytes) == encoded, '照片编码损坏：$path');
        totalPhotoBytes += bytes.length;
        _check(totalPhotoBytes <= limits.maxTotalPhotoBytes, '照片总大小超过备份上限');
        _validatePhoto(bytes, path);
        photos[path] = bytes;
      }
      for (final path in references) {
        _check(photos.containsKey(path), '备份缺少引用的照片：$path');
      }
    }
    return _Archive(
      cats,
      records,
      tiles,
      rules,
      photos,
      references,
      allIds,
      totalPhotoBytes,
    );
  }

  void _validatePhoto(Uint8List bytes, String path) {
    _check(
      bytes.isNotEmpty && bytes.length <= limits.maxPhotoBytes,
      '照片为空或超过大小上限：$path',
    );
    try {
      final decoder = img.findDecoderForData(bytes);
      final info = decoder?.startDecode(bytes);
      _check(
        info != null &&
            info.width > 0 &&
            info.height > 0 &&
            info.width * info.height <= limits.maxPhotoPixels &&
            info.numFrames == 1,
        '照片尺寸超限、损坏或不是单帧图片：$path',
      );
      _check(decoder!.decodeFrame(0) != null, '照片内容损坏：$path');
    } on BackupException {
      rethrow;
    } catch (error) {
      throw BackupException('照片内容损坏：$path', cause: error);
    }
  }
}

class _Archive {
  const _Archive(
    this.cats,
    this.records,
    this.tiles,
    this.rules,
    this.photos,
    this.references,
    this.allIds,
    this.totalPhotoBytes,
  );
  final List<Cat> cats;
  final List<CatRecord> records;
  final List<Tile> tiles;
  final List<ReminderRule> rules;
  final Map<String, Uint8List> photos;
  final Set<String> references;
  final Set<String> allIds;
  final int totalPhotoBytes;
  BackupSummary get summary => BackupSummary(
    catCount: cats.length,
    recordCount: records.length,
    tileCount: tiles.length,
    reminderRuleCount: rules.length,
    photoCount: photos.length,
    totalPhotoBytes: totalPhotoBytes,
  );
}

void _check(bool condition, String message) {
  if (!condition) throw BackupException(message);
}

Map<String, Object?> _object(Object? value, String label) {
  _check(value is Map<String, Object?>, '$label格式无效');
  return value! as Map<String, Object?>;
}

List<Map<String, Object?>> _rows(Object? value, String label) {
  _check(value is List<Object?>, '$label列表格式无效');
  return (value! as List<Object?>).map((row) => _object(row, label)).toList();
}

void _fields(Map<String, Object?> row, Set<String> fields, String label) {
  _check(
    row.length == fields.length && row.keys.every(fields.contains),
    '$label字段缺失或含未知字段',
  );
}

String _string(Object? value, String label, {int max = 256}) {
  _check(value is String && value.length <= max, '$label无效或超过长度上限');
  return value! as String;
}

String? _optionalString(Object? value, String label, {int max = 256}) =>
    value == null ? null : _string(value, label, max: max);

int _integer(Object? value, String label, {int min = 0, int max = 0x7fffffff}) {
  _check(value is int && value >= min && value <= max, '$label无效或超出范围');
  return value! as int;
}

int _timestamp(Object? value, String label) =>
    _integer(value, label, min: -62135596800000, max: 253402300799999);

int? _optionalTimestamp(Object? value, String label) =>
    value == null ? null : _timestamp(value, label);

bool _boolean(Object? value, String label) {
  _check(value is bool, '$label必须为布尔值');
  return value! as bool;
}

void _validateId(String value) {
  _check(
    RegExp(r'^[A-Za-z0-9][A-Za-z0-9._-]{0,127}$').hasMatch(value),
    '数据标识无效',
  );
}

void _validatePhotoPath(String path) {
  _check(path.startsWith('photos/'), '照片必须使用 photos/ 下的逻辑路径');
  final name = path.substring(7);
  _check(
    name.isNotEmpty &&
        name.length <= 249 &&
        name == name.trim() &&
        !name.endsWith('.') &&
        !RegExp(r'[/\\\x00-\x1f\x7f<>:"|?*]').hasMatch(name) &&
        !RegExp(
          r'^(con|prn|aux|nul|com[1-9]|lpt[1-9])(\.|$)',
          caseSensitive: false,
        ).hasMatch(name),
    '照片逻辑路径无效：$path',
  );
}

List<String> _recordPaths(String? source) {
  if (source == null) return <String>[];
  Object? decoded;
  try {
    _checkJsonDepth(source);
    decoded = jsonDecode(source);
  } catch (_) {
    throw const BackupException('记录照片列表损坏');
  }
  _check(decoded is List<Object?> && decoded.length <= 6, '记录照片列表无效或超过 6 张');
  final paths = <String>[];
  final seen = <String>{};
  for (final value in decoded! as List<Object?>) {
    final path = _string(value, '记录照片路径');
    _validatePhotoPath(path);
    _check(seen.add(path), '单条记录包含重复照片路径');
    paths.add(path);
  }
  return paths;
}

RecordType _recordType(Object? value) {
  final type = value is String ? RecordType.fromStorageKey(value) : null;
  _check(type != null, '备份包含未知记录类型');
  return type!;
}

void _validateExtra(String? source) {
  if (source == null) return;
  try {
    _checkJsonDepth(source);
    _object(jsonDecode(source), '记录附加信息');
  } catch (_) {
    throw const BackupException('记录附加信息损坏');
  }
  // Extra payloads have evolved independently of the archive schema (for
  // example the original vaccine seed used {"kind":"猫三联"}). Like
  // ParsedRecordPayload/RecordPresentation, preserve every valid JSON object
  // and let presentation fall back for missing or unknown option values.
  // Import keeps this original string; backups do not migrate user data.
}

int _recordTimestamp(Object? value, DateTime now) {
  final timestamp = _timestamp(value, '记录发生时间');
  _check(timestamp <= now.millisecondsSinceEpoch, '记录发生时间不能晚于现在');
  return timestamp;
}

void _checkJsonDepth(String source) {
  var depth = 0;
  var quoted = false;
  var escaped = false;
  for (final code in source.codeUnits) {
    if (quoted) {
      if (escaped) {
        escaped = false;
      } else if (code == 92) {
        escaped = true;
      } else if (code == 34) {
        quoted = false;
      }
    } else if (code == 34) {
      quoted = true;
    } else if (code == 91 || code == 123) {
      depth++;
      _check(depth <= 32, '备份 JSON 嵌套层级超过上限');
    } else if (code == 93 || code == 125) {
      depth--;
    }
  }
}

const _rootFields = {
  'format',
  'schemaVersion',
  'exportedAt',
  'cats',
  'records',
  'tiles',
  'reminder_rules',
  'photos',
};
const _syncFields = {'id', 'createdAt', 'updatedAt', 'deletedAt'};
const _catFields = {
  ..._syncFields,
  'name',
  'avatarPath',
  'birthday',
  'gender',
  'breed',
  'isNeutered',
  'adoptedAt',
  'themeColorIndex',
  'sortOrder',
};
const _recordFields = {
  ..._syncFields,
  'catId',
  'type',
  'occurredAt',
  'numValue',
  'textValue',
  'extraJson',
  'photoPaths',
};
const _tileFields = {
  ..._syncFields,
  'catId',
  'recordType',
  'size',
  'sortOrder',
};
const _ruleFields = {
  ..._syncFields,
  'catId',
  'recordType',
  'intervalDays',
  'advanceDays',
  'enabled',
};
