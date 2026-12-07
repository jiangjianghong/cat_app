import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../data/providers.dart';
import '../../data/services/backup_service.dart';
import 'backup_file_gateway.dart';

final backupServiceProvider = Provider<BackupService>((ref) {
  return BackupService(
    ref.watch(databaseProvider),
    ref.watch(photoStoreProvider),
  );
});

final backupFileGatewayProvider = Provider<BackupFileGateway>(
  (ref) => const FilePickerBackupFileGateway(),
);

enum BackupOperation { exporting, checking, previewing, importing }

@immutable
class BackupUiState {
  const BackupUiState({
    this.operation,
    this.notice,
    this.noticeIsError = false,
  });

  final BackupOperation? operation;
  final String? notice;
  final bool noticeIsError;

  bool get busy => operation != null;
}

class BackupUiStateController extends Notifier<BackupUiState> {
  @override
  BackupUiState build() => const BackupUiState();

  bool begin(BackupOperation operation) {
    if (state.operation != null) return false;
    state = BackupUiState(operation: operation);
    return true;
  }

  void setOperation(BackupOperation operation) {
    if (!ref.mounted) return;
    state = BackupUiState(
      operation: operation,
      notice: state.notice,
      noticeIsError: state.noticeIsError,
    );
  }

  void showNotice(String message, {bool isError = false}) {
    if (!ref.mounted) return;
    state = BackupUiState(
      operation: state.operation,
      notice: message,
      noticeIsError: isError,
    );
  }

  void finish() {
    if (!ref.mounted) return;
    state = BackupUiState(
      notice: state.notice,
      noticeIsError: state.noticeIsError,
    );
  }
}

final backupUiStateProvider =
    NotifierProvider<BackupUiStateController, BackupUiState>(
      BackupUiStateController.new,
    );

class BackupSection extends ConsumerStatefulWidget {
  const BackupSection({super.key});

  @override
  ConsumerState<BackupSection> createState() => _BackupSectionState();
}

class _BackupSectionState extends ConsumerState<BackupSection> {
  Future<void> _export() async {
    final ui = ref.read(backupUiStateProvider.notifier);
    if (!ui.begin(BackupOperation.exporting)) return;
    try {
      final service = ref.read(backupServiceProvider);
      final gateway = ref.read(backupFileGatewayProvider);
      final source = await service.exportJson();
      if (!mounted) return;
      final bytes = Uint8List.fromList(utf8.encode(source));
      if (bytes.length > service.limits.maxArchiveBytes) {
        throw const BackupException('备份数据超过大小上限，请减少照片后重试。');
      }
      final now = DateTime.now();
      final date =
          '${now.year}-${now.month.toString().padLeft(2, '0')}-'
          '${now.day.toString().padLeft(2, '0')}';
      final saved = await gateway.save(
        bytes,
        fileName: 'cat_app_backup_$date.json',
      );
      if (!mounted) return;
      ui.showNotice(switch (saved) {
        BackupSaveResult.saved => '备份已保存，请妥善保存文件。',
        BackupSaveResult.browserDownload => '已交给浏览器下载，请检查下载列表并确认文件已保存。',
        BackupSaveResult.cancelled => '已取消导出。',
      });
    } catch (error) {
      ui.showNotice(_errorMessage(error, exporting: true), isError: true);
    } finally {
      ui.finish();
    }
  }

  Future<void> _import() async {
    final ui = ref.read(backupUiStateProvider.notifier);
    if (!ui.begin(BackupOperation.checking)) return;
    try {
      final service = ref.read(backupServiceProvider);
      final gateway = ref.read(backupFileGatewayProvider);
      final file = await gateway.pick(maxBytes: service.limits.maxArchiveBytes);
      if (!mounted) return;
      if (file == null) {
        ui.showNotice('已取消导入。');
        return;
      }
      // Check the bytes before decoding or parsing, including injected gateways.
      if (file.bytes.length > service.limits.maxArchiveBytes) {
        throw const BackupException('备份文件超过大小上限，请选择较小的备份文件。');
      }
      if (file.bytes.isEmpty) {
        throw const BackupException('备份文件为空，请重新选择文件。');
      }
      final source = utf8.decode(file.bytes);
      final summary = service.inspectJson(source);
      if (!mounted) return;
      ui.setOperation(BackupOperation.previewing);
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) =>
            _BackupPreviewDialog(fileName: file.name, summary: summary),
      );
      if (confirmed != true) {
        ui.showNotice('已取消导入。');
        return;
      }
      ui.setOperation(BackupOperation.importing);
      final result = await service.importJson(source);
      ui.showNotice(
        '导入完成：新增 ${result.summary.catCount} 只猫咪、'
        '${result.summary.recordCount} 条记录和 ${result.summary.photoCount} 张照片。'
        '现有档案已保留。',
      );
    } catch (error) {
      ui.showNotice(_errorMessage(error, exporting: false), isError: true);
    } finally {
      ui.finish();
    }
  }

  String _errorMessage(Object error, {required bool exporting}) {
    if (error is BackupException) return error.message;
    if (error is BackupFileException) return error.message;
    if (error is FormatException) {
      return '无法读取备份内容，请选择本应用导出的完整 JSON 备份文件。';
    }
    return exporting ? '导出失败，请检查文件权限或可用空间后重试。' : '导入失败，请确认备份文件完整且可读取后重试。';
  }

  String? _progressText(BackupOperation? operation) => switch (operation) {
    BackupOperation.exporting => '正在准备并保存备份…',
    BackupOperation.checking => '正在读取并检查备份…',
    BackupOperation.previewing => '请确认备份内容。',
    BackupOperation.importing => '正在导入，请稍候…',
    null => null,
  };

  @override
  Widget build(BuildContext context) {
    final palette = CreamPalette.of(Theme.of(context).brightness);
    final ui = ref.watch(backupUiStateProvider);
    final busy = ui.busy;
    final progressText = _progressText(ui.operation);
    return Material(
      color: palette.surface,
      borderRadius: BorderRadius.circular(24),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('数据备份', style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 16),
            const Text('导出猫咪档案、记录、磁贴、提醒规则和照片，在其他设备导入。'),
            const SizedBox(height: 8),
            Text(
              '备份文件包含私人资料与照片，请保存在安全的位置。'
              '导入会创建新猫咪档案，保留现有资料。',
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: palette.textSecondary),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                OutlinedButton.icon(
                  key: const ValueKey('backup-export'),
                  onPressed: busy ? null : _export,
                  icon: const Icon(Icons.file_upload_outlined),
                  label: const Text('导出备份'),
                ),
                OutlinedButton.icon(
                  key: const ValueKey('backup-import'),
                  onPressed: busy ? null : _import,
                  icon: const Icon(Icons.file_download_outlined),
                  label: const Text('导入备份'),
                ),
              ],
            ),
            if (progressText case final String message) ...[
              const SizedBox(height: 16),
              Semantics(liveRegion: true, child: Text(message)),
              if (ui.operation != BackupOperation.previewing) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(),
              ],
            ],
            if (ui.notice case final String message) ...[
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  message,
                  key: const ValueKey('backup-notice'),
                  style: TextStyle(
                    color: ui.noticeIsError
                        ? Theme.of(context).colorScheme.error
                        : palette.textPrimary,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BackupPreviewDialog extends StatefulWidget {
  const _BackupPreviewDialog({required this.fileName, required this.summary});

  final String fileName;
  final BackupSummary summary;

  @override
  State<_BackupPreviewDialog> createState() => _BackupPreviewDialogState();
}

class _BackupPreviewDialogState extends State<_BackupPreviewDialog> {
  bool _submitted = false;

  void _resolve(bool confirmed) {
    if (_submitted) return;
    setState(() => _submitted = true);
    Navigator.of(context).pop(confirmed);
  }

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    return AlertDialog(
      title: const Text('导入备份预览'),
      scrollable: true,
      content: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(widget.fileName, maxLines: 3, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 16),
          Text('猫咪档案：${summary.catCount} 只'),
          Text('记录：${summary.recordCount} 条'),
          Text('磁贴：${summary.tileCount} 个'),
          Text('提醒规则：${summary.reminderRuleCount} 条'),
          Text('照片：${summary.photoCount} 张'),
          const SizedBox(height: 16),
          const Text('将为备份中的猫咪建立新档案，现有猫咪和记录会保留。重复导入会创建重复档案。'),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _submitted ? null : () => _resolve(false),
          child: const Text('取消'),
        ),
        FilledButton(
          key: const ValueKey('backup-confirm-import'),
          onPressed: _submitted ? null : () => _resolve(true),
          child: const Text('导入为新猫'),
        ),
      ],
    );
  }
}
