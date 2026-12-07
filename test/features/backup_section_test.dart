import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:cat_app/core/theme/app_theme.dart';
import 'package:cat_app/data/services/backup_service.dart';
import 'package:cat_app/features/settings/backup_file_gateway.dart';
import 'package:cat_app/features/settings/backup_section.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

const _summary = BackupSummary(
  catCount: 2,
  recordCount: 12,
  tileCount: 4,
  reminderRuleCount: 3,
  photoCount: 5,
  totalPhotoBytes: 100,
);

class _Service implements BackupService {
  _Service({this.limits = const BackupLimits()});

  @override
  final BackupLimits limits;
  String source = '{"猫咪":"奶茶"}';
  Object? exportError;
  Object? inspectError;
  Object? importError;
  Completer<String>? exporting;
  Completer<BackupImportResult>? importing;
  int exportCalls = 0;
  int inspectCalls = 0;
  int importCalls = 0;
  String? inspectedSource;
  String? importedSource;

  @override
  Future<String> exportJson() async {
    exportCalls++;
    final error = exportError;
    if (error != null) throw error;
    return exporting == null ? source : await exporting!.future;
  }

  @override
  BackupSummary inspectJson(String source) {
    inspectCalls++;
    inspectedSource = source;
    final error = inspectError;
    if (error != null) throw error;
    return _summary;
  }

  @override
  Future<BackupImportResult> importJson(String source) async {
    importCalls++;
    importedSource = source;
    final error = importError;
    if (error != null) throw error;
    return importing == null
        ? BackupImportResult(summary: _summary, catIds: ['new-a', 'new-b'])
        : await importing!.future;
  }
}

class _Files implements BackupFileGateway {
  PickedBackupFile? selected = PickedBackupFile(
    name: 'cat-backup.json',
    bytes: Uint8List.fromList(utf8.encode('{"cats":[]}')),
  );
  BackupSaveResult saveResult = BackupSaveResult.saved;
  Object? pickError;
  Object? saveError;
  Completer<PickedBackupFile?>? picking;
  Completer<BackupSaveResult>? saving;
  int pickCalls = 0;
  int saveCalls = 0;
  int? receivedMaxBytes;
  Uint8List? savedBytes;
  String? savedName;

  @override
  Future<PickedBackupFile?> pick({required int maxBytes}) async {
    pickCalls++;
    receivedMaxBytes = maxBytes;
    final error = pickError;
    if (error != null) throw error;
    return picking == null ? selected : await picking!.future;
  }

  @override
  Future<BackupSaveResult> save(
    Uint8List bytes, {
    required String fileName,
  }) async {
    saveCalls++;
    savedBytes = bytes;
    savedName = fileName;
    final error = saveError;
    if (error != null) throw error;
    return saving == null ? saveResult : await saving!.future;
  }
}

void main() {
  Future<void> flush(WidgetTester tester) async {
    for (var frame = 0; frame < 5; frame++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> mount(
    WidgetTester tester, {
    required _Service service,
    required _Files files,
    double textScale = 1,
    Brightness brightness = Brightness.light,
  }) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          backupServiceProvider.overrideWithValue(service),
          backupFileGatewayProvider.overrideWithValue(files),
        ],
        child: MaterialApp(
          theme: buildAppTheme(brightness: brightness, accent: Colors.orange),
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(textScale),
              disableAnimations: true,
            ),
            child: child!,
          ),
          home: const Scaffold(
            body: SingleChildScrollView(child: BackupSection()),
          ),
        ),
      ),
    );
    await flush(tester);
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  Finder action(String name) => find.byKey(ValueKey('backup-$name'));

  testWidgets('导出使用 UTF-8 文件并显示保存成功', (tester) async {
    final service = _Service();
    final files = _Files();
    await mount(tester, service: service, files: files);
    await tester.tap(action('export'));
    await flush(tester);

    expect(service.exportCalls, 1);
    expect(files.saveCalls, 1);
    expect(utf8.decode(files.savedBytes!), service.source);
    expect(
      files.savedName,
      matches(r'^cat_app_backup_\d{4}-\d{2}-\d{2}\.json$'),
    );
    expect(find.text('备份已保存，请妥善保存文件。'), findsOneWidget);
    expect(
      tester.widget<OutlinedButton>(action('export')).onPressed,
      isNotNull,
    );
  });

  testWidgets('取消保存不显示导出成功', (tester) async {
    final files = _Files()..saveResult = BackupSaveResult.cancelled;
    await mount(tester, service: _Service(), files: files);
    await tester.tap(action('export'));
    await flush(tester);

    expect(find.text('已取消导出。'), findsOneWidget);
    expect(find.textContaining('备份已保存'), findsNothing);
    expect(find.textContaining('已交给浏览器下载'), findsNothing);
  });

  testWidgets('浏览器下载交接提示检查下载列表，不宣称已保存或取消', (tester) async {
    final files = _Files()..saveResult = BackupSaveResult.browserDownload;
    await mount(tester, service: _Service(), files: files);
    await tester.tap(action('export'));
    await flush(tester);
    expect(find.text('已交给浏览器下载，请检查下载列表并确认文件已保存。'), findsOneWidget);
    expect(find.text('备份已保存，请妥善保存文件。'), findsNothing);
    expect(find.text('已取消导出。'), findsNothing);
    expect(
      tester.widget<OutlinedButton>(action('export')).onPressed,
      isNotNull,
    );
  });

  testWidgets('导出失败显示可读错误并允许重试', (tester) async {
    final service = _Service()..exportError = StateError('internal');
    final files = _Files();
    await mount(tester, service: service, files: files);
    await tester.tap(action('export'));
    await flush(tester);
    expect(find.text('导出失败，请检查文件权限或可用空间后重试。'), findsOneWidget);
    expect(find.textContaining('internal'), findsNothing);
    expect(files.saveCalls, 0);

    service.exportError = null;
    await tester.tap(action('export'));
    await flush(tester);
    expect(service.exportCalls, 2);
    expect(files.saveCalls, 1);
    expect(find.text('备份已保存，请妥善保存文件。'), findsOneWidget);
  });

  testWidgets('导出忙碌期间禁止重复操作和导入', (tester) async {
    final pending = Completer<String>();
    final service = _Service()..exporting = pending;
    final files = _Files();
    await mount(tester, service: service, files: files);
    await tester.tap(action('export'));
    await tester.tap(action('export'));
    await tester.tap(action('import'));
    await tester.pump();
    expect(service.exportCalls, 1);
    expect(files.pickCalls, 0);
    expect(tester.widget<OutlinedButton>(action('export')).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(action('import')).onPressed, isNull);

    pending.complete(service.source);
    await flush(tester);
    expect(files.saveCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入先预览所有数量，确认后仅导入一次', (tester) async {
    final pending = Completer<BackupImportResult>();
    final service = _Service()..importing = pending;
    final files = _Files();
    await mount(tester, service: service, files: files);
    await tester.tap(action('import'));
    await flush(tester);

    expect(find.text('导入备份预览'), findsOneWidget);
    expect(find.text('cat-backup.json'), findsOneWidget);
    expect(find.text('猫咪档案：2 只'), findsOneWidget);
    expect(find.text('记录：12 条'), findsOneWidget);
    expect(find.text('磁贴：4 个'), findsOneWidget);
    expect(find.text('提醒规则：3 条'), findsOneWidget);
    expect(find.text('照片：5 张'), findsOneWidget);
    expect(find.textContaining('重复导入会创建重复档案'), findsOneWidget);
    expect(service.inspectCalls, 1);
    expect(service.importCalls, 0);
    expect(files.receivedMaxBytes, service.limits.maxArchiveBytes);

    // Capture one frame's handler and deliver two immediate activations. The
    // dialog closes on the first; a second pointer tap would just miss it.
    final confirm = tester
        .widget<FilledButton>(action('confirm-import'))
        .onPressed!;
    confirm();
    confirm();
    await flush(tester);
    expect(service.importCalls, 1);
    expect(service.importedSource, service.inspectedSource);
    expect(tester.widget<OutlinedButton>(action('import')).onPressed, isNull);
    expect(tester.widget<OutlinedButton>(action('export')).onPressed, isNull);
    pending.complete(
      BackupImportResult(summary: _summary, catIds: ['new-a', 'new-b']),
    );
    await flush(tester);
    expect(find.textContaining('导入完成：新增 2 只猫咪、12 条记录和 5 张照片。'), findsOneWidget);
    expect(find.textContaining('现有档案已保留'), findsOneWidget);
  });

  testWidgets('取消文件选择不检查或导入数据', (tester) async {
    final service = _Service();
    final files = _Files()..selected = null;
    await mount(tester, service: service, files: files);
    await tester.tap(action('import'));
    await flush(tester);
    expect(service.inspectCalls, 0);
    expect(service.importCalls, 0);
    expect(find.text('已取消导入。'), findsOneWidget);
  });

  testWidgets('取消预览不会导入现有档案', (tester) async {
    final service = _Service();
    await mount(tester, service: service, files: _Files());
    await tester.tap(action('import'));
    await flush(tester);
    await tester.tap(find.text('取消'));
    await flush(tester);
    expect(service.inspectCalls, 1);
    expect(service.importCalls, 0);
    expect(find.text('已取消导入。'), findsOneWidget);
  });

  testWidgets('超限文件在解码与检查前拒绝', (tester) async {
    final service = _Service(limits: const BackupLimits(maxArchiveBytes: 8));
    final files = _Files()
      ..selected = PickedBackupFile(name: 'large.json', bytes: Uint8List(9));
    await mount(tester, service: service, files: files);
    await tester.tap(action('import'));
    await flush(tester);
    expect(service.inspectCalls, 0);
    expect(service.importCalls, 0);
    expect(find.text('备份文件超过大小上限，请选择较小的备份文件。'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('空文件不进入备份解析', (tester) async {
    final service = _Service();
    final files = _Files()
      ..selected = PickedBackupFile(name: 'empty.json', bytes: Uint8List(0));
    await mount(tester, service: service, files: files);
    await tester.tap(action('import'));
    await flush(tester);
    expect(service.inspectCalls, 0);
    expect(find.text('备份文件为空，请重新选择文件。'), findsOneWidget);
  });

  testWidgets('非法 UTF-8 文件显示可读错误且不解析', (tester) async {
    final service = _Service();
    final files = _Files()
      ..selected = PickedBackupFile(
        name: 'broken.json',
        bytes: Uint8List.fromList([0xff]),
      );
    await mount(tester, service: service, files: files);
    await tester.tap(action('import'));
    await flush(tester);
    expect(service.inspectCalls, 0);
    expect(service.importCalls, 0);
    expect(find.textContaining('请选择本应用导出的完整 JSON 备份文件'), findsOneWidget);
  });

  testWidgets('损坏备份显示校验错误且不会弹出确认', (tester) async {
    final service = _Service()
      ..inspectError = const BackupException('备份版本不受支持');
    await mount(tester, service: service, files: _Files());
    await tester.tap(action('import'));
    await flush(tester);
    expect(find.text('备份版本不受支持'), findsOneWidget);
    expect(find.byType(AlertDialog), findsNothing);
    expect(service.importCalls, 0);
  });

  testWidgets('导入失败恢复操作按钮并显示服务错误', (tester) async {
    final service = _Service()
      ..importError = const BackupException('照片保存失败，请检查可用空间');
    await mount(tester, service: service, files: _Files());
    await tester.tap(action('import'));
    await flush(tester);
    await tester.tap(action('confirm-import'));
    await flush(tester);
    expect(find.text('照片保存失败，请检查可用空间'), findsOneWidget);
    expect(find.textContaining('导入完成'), findsNothing);
    expect(
      tester.widget<OutlinedButton>(action('import')).onPressed,
      isNotNull,
    );
  });

  testWidgets('读取文件忙碌时阻止再次导入或导出', (tester) async {
    final pending = Completer<PickedBackupFile?>();
    final service = _Service();
    final files = _Files()..picking = pending;
    await mount(tester, service: service, files: files);
    await tester.tap(action('import'));
    await tester.tap(action('import'));
    await tester.tap(action('export'));
    await tester.pump();
    expect(files.pickCalls, 1);
    expect(service.exportCalls, 0);
    pending.complete(null);
    await flush(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('导出期间离开页面不会打开文件保存或更新销毁状态', (tester) async {
    final pending = Completer<String>();
    final service = _Service()..exporting = pending;
    final files = _Files();
    await mount(tester, service: service, files: files);
    await tester.tap(action('export'));
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(service.source);
    await flush(tester);
    expect(files.saveCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('选择文件期间离开页面不会继续解析或弹窗', (tester) async {
    final pending = Completer<PickedBackupFile?>();
    final service = _Service();
    final files = _Files()..picking = pending;
    await mount(tester, service: service, files: files);
    await tester.tap(action('import'));
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(files.selected);
    await flush(tester);
    expect(service.inspectCalls, 0);
    expect(service.importCalls, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入完成前离开页面不会更新已销毁状态', (tester) async {
    final pending = Completer<BackupImportResult>();
    final service = _Service()..importing = pending;
    await mount(tester, service: service, files: _Files());
    await tester.tap(action('import'));
    await flush(tester);
    await tester.tap(action('confirm-import'));
    await flush(tester);
    await tester.pumpWidget(const SizedBox.shrink());
    pending.complete(
      BackupImportResult(summary: _summary, catIds: ['new-a', 'new-b']),
    );
    await flush(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏大字号深色模式下操作和预览无溢出', (tester) async {
    tester.view.physicalSize = const Size(320, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await mount(
      tester,
      service: _Service(),
      files: _Files(),
      textScale: 1.8,
      brightness: Brightness.dark,
    );
    await tester.ensureVisible(action('import'));
    await tester.tap(action('import'));
    await flush(tester);
    expect(find.text('导入为新猫'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('取消'));
    await flush(tester);
    expect(tester.takeException(), isNull);
  });
}
