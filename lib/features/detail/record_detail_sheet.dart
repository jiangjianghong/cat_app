import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/colors.dart';
import '../../core/widgets/paw_toast.dart';
import '../../data/cloud/account_avatars.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/db/database.dart';
import '../../data/models/record_presentation.dart';
import '../../data/providers.dart';
import '../cat/widgets/stored_photo.dart';
import '../record/record_sheet.dart';

Future<void> showRecordDetailSheet(
  BuildContext context, {
  required RecordPresentation record,
  bool allowActions = true,
}) {
  final BuildContext hostContext = context;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    useSafeArea: true,
    builder: (BuildContext sheetContext) => _RecordDetailBody(
      record: record,
      hostContext: hostContext,
      allowActions: allowActions,
    ),
  );
}

class _RecordDetailBody extends ConsumerStatefulWidget {
  const _RecordDetailBody({
    required this.record,
    required this.hostContext,
    required this.allowActions,
  });

  final RecordPresentation record;
  final BuildContext hostContext;
  final bool allowActions;

  @override
  ConsumerState<_RecordDetailBody> createState() => _RecordDetailBodyState();
}

class _RecordDetailBodyState extends ConsumerState<_RecordDetailBody> {
  bool _busy = false;
  String? _error;

  Future<void> _edit() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final CatRecord? full = await ref
          .read(recordRepositoryProvider)
          .getById(widget.record.recordId);
      if (!mounted) return;
      if (full == null) {
        setState(() {
          _busy = false;
          _error = '这条记录已不存在';
        });
        return;
      }
      Navigator.of(context).pop();
      if (widget.hostContext.mounted) {
        await showRecordSheet(
          widget.hostContext,
          catId: full.catId,
          type: widget.record.type,
          editingRecord: full,
        );
      }
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '暂时无法打开编辑，请重试';
        });
      }
    }
  }

  Future<void> _delete() async {
    if (_busy) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: Text('删除这条${widget.record.type.label}记录？'),
        content: const Text('删除后无法恢复，相关的统计与提醒倒计时会自动重新计算。'),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref
          .read(recordSubmissionServiceProvider)
          .delete(widget.record.recordId);
      if (!mounted) return;
      Navigator.of(context).pop();
      if (widget.hostContext.mounted) {
        showPawToast(widget.hostContext, '已删除${widget.record.type.label}记录');
      }
    } on Object {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = '删除失败，请重试';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final RecordPresentation record = widget.record;
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    return PopScope(
      canPop: !_busy,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * .85,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 32),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Icon(
                    record.type.icon,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      record.type.label,
                      style: Theme.of(context).textTheme.headlineSmall,
                    ),
                  ),
                  IconButton(
                    tooltip: '关闭详情',
                    onPressed: _busy ? null : () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                DateFormat(
                  'yyyy 年 M 月 d 日  HH:mm',
                ).format(record.occurredAt.toLocal()),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              if (record.createdBy case final String creatorId)
                _RecordCreatorBadge(
                  userId: creatorId,
                  palette: palette,
                ),
              const SizedBox(height: 20),
              if (!record.details.values.contains(record.primarySummary))
                SelectableText(
                  record.primarySummary,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              for (final MapEntry<String, String> detail
                  in record.details.entries)
                Padding(
                  padding: const EdgeInsets.only(top: 14),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        detail.key,
                        style: Theme.of(context).textTheme.labelMedium,
                      ),
                      const SizedBox(height: 4),
                      SelectableText(detail.value),
                    ],
                  ),
                ),
              if (record.note != null) ...<Widget>[
                const SizedBox(height: 20),
                Text('备注', style: Theme.of(context).textTheme.titleSmall),
                const SizedBox(height: 8),
                SelectableText(record.note!),
              ],
              if (record.photoPaths.isNotEmpty) ...<Widget>[
                const SizedBox(height: 24),
                Text(
                  '照片 · ${record.photoPaths.length}',
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: <Widget>[
                    for (var i = 0; i < record.photoPaths.length; i++)
                      Semantics(
                        button: true,
                        label: '查看第 ${i + 1} 张照片',
                        child: InkWell(
                          onTap: () => Navigator.of(context).push<void>(
                            MaterialPageRoute<void>(
                              builder: (_) => _PhotoViewer(
                                paths: record.photoPaths,
                                initialIndex: i,
                              ),
                            ),
                          ),
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(14),
                            child: SizedBox.square(
                              dimension: 100,
                              child: StoredPhoto(path: record.photoPaths[i]),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ],
              if (_error case final String message) ...<Widget>[
                const SizedBox(height: 16),
                Semantics(
                  liveRegion: true,
                  child: Text(
                    message,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
              ],
              if (widget.allowActions) ...<Widget>[
                const SizedBox(height: 24),
                Divider(color: palette.divider),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: <Widget>[
                    OutlinedButton.icon(
                      key: const ValueKey<String>('record-detail-edit'),
                      onPressed: _busy ? null : _edit,
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('编辑记录'),
                    ),
                    TextButton.icon(
                      key: const ValueKey<String>('record-detail-delete'),
                      onPressed: _busy ? null : _delete,
                      style: TextButton.styleFrom(
                        foregroundColor: Theme.of(context).colorScheme.error,
                      ),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('删除记录'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RecordCreatorBadge extends ConsumerWidget {
  const _RecordCreatorBadge({required this.userId, required this.palette});

  final String userId;
  final CreamPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CachedProfile? profile = ref
        .watch(cachedProfileProvider(userId))
        .value;
    if (profile == null) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          AccountAvatarBadge(avatarKey: profile.avatarKey, size: 20),
          const SizedBox(width: 6),
          Text(
            '由 ${profile.displayName} 记录',
            key: const ValueKey<String>('record-detail-creator'),
            style: Theme.of(
              context,
            ).textTheme.bodySmall?.copyWith(color: palette.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _PhotoViewer extends StatefulWidget {
  const _PhotoViewer({required this.paths, required this.initialIndex});
  final List<String> paths;
  final int initialIndex;
  @override
  State<_PhotoViewer> createState() => _PhotoViewerState();
}

class _PhotoViewerState extends State<_PhotoViewer> {
  late final PageController _controller = PageController(
    initialPage: widget.initialIndex,
  );
  late int _index = widget.initialIndex;

  void _showPage(int index) {
    if (index < 0 || index >= widget.paths.length || index == _index) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.jumpToPage(index);
      return;
    }
    _controller.animateToPage(
      index,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOut,
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
    bindings: {
      const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
          _showPage(_index - 1),
      const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
          _showPage(_index + 1),
    },
    child: Focus(
      autofocus: true,
      child: Scaffold(
        appBar: AppBar(
          title: Text('${_index + 1} / ${widget.paths.length}'),
          actions: [
            IconButton(
              tooltip: '上一张照片',
              onPressed: _index > 0 ? () => _showPage(_index - 1) : null,
              icon: const Icon(Icons.chevron_left),
            ),
            IconButton(
              tooltip: '下一张照片',
              onPressed: _index < widget.paths.length - 1
                  ? () => _showPage(_index + 1)
                  : null,
              icon: const Icon(Icons.chevron_right),
            ),
          ],
        ),
        body: PageView.builder(
          controller: _controller,
          itemCount: widget.paths.length,
          onPageChanged: (index) => setState(() => _index = index),
          itemBuilder: (_, index) => InteractiveViewer(
            minScale: 1,
            maxScale: 5,
            child: Center(
              child: StoredPhoto(
                path: widget.paths[index],
                fit: BoxFit.contain,
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
