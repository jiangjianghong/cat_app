import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;

enum BackupSaveResult { saved, browserDownload, cancelled }

typedef BackupFileSaver =
    Future<Uri?> Function(Uint8List bytes, {required String fileName});

/// Keeps native file dialogs outside the backup workflow so it can be tested.
abstract interface class BackupFileGateway {
  Future<BackupSaveResult> save(Uint8List bytes, {required String fileName});

  Future<PickedBackupFile?> pick({required int maxBytes});
}

class PickedBackupFile {
  const PickedBackupFile({required this.name, required this.bytes});

  final String name;
  final Uint8List bytes;
}

class BackupFileException implements Exception {
  const BackupFileException(this.message);

  final String message;

  @override
  String toString() => message;
}

class FilePickerBackupFileGateway implements BackupFileGateway {
  const FilePickerBackupFileGateway({this.isWeb = kIsWeb, this.saveFile});

  final bool isWeb;
  final BackupFileSaver? saveFile;

  @override
  Future<BackupSaveResult> save(
    Uint8List bytes, {
    required String fileName,
  }) async {
    final saved = await (saveFile ?? _saveWithFilePicker)(
      bytes,
      fileName: fileName,
    );
    // The default web backend triggers a download and returns null. The browser
    // owns its completion and cancellation, so this is only a handoff result.
    if (isWeb) return BackupSaveResult.browserDownload;
    return saved == null ? BackupSaveResult.cancelled : BackupSaveResult.saved;
  }

  static Future<Uri?> _saveWithFilePicker(
    Uint8List bytes, {
    required String fileName,
  }) => FilePicker.saveFile(
    fileName: fileName,
    bytes: bytes,
    mimeType: 'application/json',
    dialogTitle: '保存猫咪档案备份',
  );

  @override
  Future<PickedBackupFile?> pick({required int maxBytes}) async {
    try {
      // v13 uses pickFile for single selection and streams instead of withData.
      final selected = await FilePicker.pickFile(
        dialogTitle: '选择猫咪档案备份',
        type: FileType.custom,
        allowedExtensions: const ['json'],
      );
      if (selected == null) return null;

      final reportedLength = selected.lengthSync() ?? await selected.length();
      if (reportedLength != null && reportedLength > maxBytes) {
        throw const BackupFileException('备份文件超过大小上限，请选择较小的备份文件。');
      }

      // Bound the read as well: a file's metadata can be missing or inaccurate.
      final buffer = BytesBuilder(copy: false);
      var length = 0;
      await for (final chunk in selected.readAsByteStream()) {
        length += chunk.length;
        if (length > maxBytes) {
          throw const BackupFileException('备份文件超过大小上限，请选择较小的备份文件。');
        }
        buffer.add(chunk);
      }
      return PickedBackupFile(name: selected.name, bytes: buffer.takeBytes());
    } finally {
      if (!isWeb) {
        try {
          await FilePicker.clearTemporaryFiles();
        } catch (_) {
          // Best-effort cleanup of Android cache copies of plaintext backups.
        }
      }
    }
  }
}
