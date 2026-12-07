import 'dart:typed_data';

import 'package:cat_app/features/settings/backup_file_gateway.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final bytes = Uint8List.fromList([1, 2, 3]);

  test('本机文件选择器返回路径后才报告保存完成，并原样传递文件', () async {
    Uint8List? receivedBytes;
    String? receivedName;
    final gateway = FilePickerBackupFileGateway(
      isWeb: false,
      saveFile: (value, {required fileName}) async {
        receivedBytes = value;
        receivedName = fileName;
        return Uri.file('C:/backups/cat.json');
      },
    );
    expect(
      await gateway.save(bytes, fileName: 'cat.json'),
      BackupSaveResult.saved,
    );
    expect(receivedBytes, same(bytes));
    expect(receivedName, 'cat.json');
  });

  test('本机选择器返回 null 表示取消保存', () async {
    final gateway = FilePickerBackupFileGateway(
      isWeb: false,
      saveFile: (_, {required fileName}) async => null,
    );
    expect(
      await gateway.save(bytes, fileName: 'cat.json'),
      BackupSaveResult.cancelled,
    );
  });

  test('Web 默认下载返回 null 表示交给浏览器，不冒充取消或已保存', () async {
    final gateway = FilePickerBackupFileGateway(
      isWeb: true,
      saveFile: (_, {required fileName}) async => null,
    );
    expect(
      await gateway.save(bytes, fileName: 'cat.json'),
      BackupSaveResult.browserDownload,
    );
  });

  test('浏览器下载调用抛错仍上报失败，不报告已交接', () async {
    final gateway = FilePickerBackupFileGateway(
      isWeb: true,
      saveFile: (_, {required fileName}) async =>
          throw StateError('download blocked'),
    );
    await expectLater(
      gateway.save(bytes, fileName: 'cat.json'),
      throwsStateError,
    );
  });
}
