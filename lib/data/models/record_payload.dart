import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../db/database.dart';

@immutable
class ParsedRecordPayload {
  const ParsedRecordPayload({required this.extra, required this.photoPaths});

  final Map<String, Object?> extra;
  final List<String> photoPaths;

  /// The two JSON columns fail independently, affecting only this record.
  static ParsedRecordPayload parse(CatRecord record) {
    Map<String, Object?> extra = const <String, Object?>{};
    List<String> photos = const <String>[];
    try {
      final Object? decoded = jsonDecode(record.extraJson ?? 'null');
      if (decoded is Map<String, Object?>) {
        extra = Map<String, Object?>.unmodifiable(
          decoded.map(
            (String key, Object? value) =>
                MapEntry<String, Object?>(key, _freezeJson(value)),
          ),
        );
      }
    } on FormatException {
      // Invalid legacy payloads do not prevent history or orphan cleanup.
    }
    try {
      final Object? decoded = jsonDecode(record.photoPaths ?? 'null');
      if (decoded is List<Object?>) {
        photos = List<String>.unmodifiable(
          decoded
              .whereType<String>()
              .map((String path) => path.trim())
              .where((String path) => path.isNotEmpty),
        );
      }
    } on FormatException {
      // Keep a usable extra payload even if the photo column is damaged.
    }
    return ParsedRecordPayload(extra: extra, photoPaths: photos);
  }

  static Object? _freezeJson(Object? value) => switch (value) {
    final Map<String, Object?> map => Map<String, Object?>.unmodifiable(
      map.map(
        (String key, Object? item) =>
            MapEntry<String, Object?>(key, _freezeJson(item)),
      ),
    ),
    final List<Object?> list => List<Object?>.unmodifiable(
      list.map(_freezeJson),
    ),
    _ => value,
  };
}
