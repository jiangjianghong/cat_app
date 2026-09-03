import 'package:flutter/foundation.dart';

@immutable
class PendingPhoto {
  const PendingPhoto({required this.sourceName, required this.bytes});

  final String sourceName;
  final Uint8List bytes;

  @override
  bool operator ==(Object other) =>
      other is PendingPhoto &&
      other.sourceName == sourceName &&
      listEquals(other.bytes, bytes);

  @override
  int get hashCode => Object.hash(sourceName, Object.hashAll(bytes));
}
