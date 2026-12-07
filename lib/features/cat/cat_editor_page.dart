import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/colors.dart';
import '../../data/cloud/cloud_error_mapper.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/db/database.dart';
import '../../data/db/web_database_options.dart';
import '../../data/models/cat_draft.dart';
import '../../data/models/enums.dart';
import '../../data/photo/photo_store.dart';
import '../../data/providers.dart';
import '../../data/repositories/cat_repository.dart';
import '../../data/services/cat_profile_service.dart';
import '../home/tile_edit_mode.dart';
import 'avatar_crop_page.dart';
import 'cat_editor_controller.dart';

class CatEditorPage extends ConsumerStatefulWidget {
  const CatEditorPage({this.catId, super.key});

  final String? catId;

  @override
  ConsumerState<CatEditorPage> createState() => _CatEditorPageState();
}

class _CatEditorPageState extends ConsumerState<CatEditorPage> {
  final TextEditingController _name = TextEditingController();
  final TextEditingController _breed = TextEditingController();
  bool _hydrated = false;
  CatDraft? _initialDraft;
  bool _attemptedSave = false;
  bool _picking = false;
  bool _deleting = false;
  bool _confirmingLeave = false;
  String? _actionError;

  CatEditorController get _controller =>
      ref.read(catEditorControllerProvider(widget.catId).notifier);

  @override
  void didUpdateWidget(covariant CatEditorPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.catId != widget.catId) {
      _hydrated = false;
      _initialDraft = null;
      _attemptedSave = false;
      _actionError = null;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _breed.dispose();
    super.dispose();
  }

  void _change(CatDraft Function(CatDraft draft) update) {
    final CatEditorState? current = ref
        .read(catEditorControllerProvider(widget.catId))
        .value;
    if (current == null || current.isSaving || _deleting) return;
    _controller.replaceDraft(update(current.draft));
    if (_actionError != null) setState(() => _actionError = null);
  }

  @override
  Widget build(BuildContext context) {
    final AsyncValue<CatEditorState> editor = ref.watch(
      catEditorControllerProvider(widget.catId),
    );
    final AsyncValue<Cat?>? existing = widget.catId == null
        ? null
        : ref.watch(catProvider(widget.catId!));
    final bool busy =
        (editor.value?.isSaving ?? false) ||
        _deleting ||
        _picking ||
        _confirmingLeave;
    final CatDraft? draft = editor.value?.draft;
    final bool isDirty =
        draft != null &&
        _initialDraft != null &&
        !_sameDraft(draft, _initialDraft!);
    return PopScope(
      canPop: !busy && !isDirty,
      onPopInvokedWithResult: (bool didPop, Object? result) {
        if (!didPop && !busy && isDirty) _leave();
      },
      child: Scaffold(
        appBar: AppBar(
          leading: IconButton(
            tooltip: '返回',
            onPressed: busy ? null : _leave,
            icon: const Icon(Icons.arrow_back),
          ),
          title: Text(widget.catId == null ? '添加猫咪' : '编辑猫咪'),
        ),
        body: SafeArea(
          child: editor.when(
            loading: () => Center(
              child: Semantics(
                label: '正在读取猫咪资料',
                child: const CircularProgressIndicator(),
              ),
            ),
            error: (Object error, StackTrace stackTrace) => _loadError(error),
            data: (CatEditorState state) {
              if (existing?.hasValue == true &&
                  existing!.value == null &&
                  !_deleting) {
                return _loadError(CatNotFoundException(widget.catId!));
              }
              if (!_hydrated) {
                _name.text = state.draft.name;
                _breed.text = state.draft.breed ?? '';
                _initialDraft = state.draft;
                _hydrated = true;
              }
              return _form(state);
            },
          ),
        ),
      ),
    );
  }

  Widget _loadError(Object error) {
    final bool missing = error is CatNotFoundException;
    final String message = error is WebPersistenceUnavailable
        ? error.message
        : missing
        ? '这只猫咪不存在或已被删除'
        : '资料读取失败，请重试';
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(
              missing ? Icons.pets_outlined : Icons.cloud_off_outlined,
              size: 48,
            ),
            const SizedBox(height: 16),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 16),
            if (!missing)
              OutlinedButton(
                onPressed: () {
                  if (error is WebPersistenceUnavailable) {
                    ref.invalidate(databaseProvider);
                  }
                  ref.invalidate(catEditorControllerProvider(widget.catId));
                  if (widget.catId != null) {
                    ref.invalidate(catProvider(widget.catId!));
                  }
                },
                child: const Text('重试'),
              ),
            TextButton(
              onPressed: () => context.go('/'),
              child: const Text('返回首页'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _form(CatEditorState state) {
    final CatDraft draft = state.draft;
    final String? existingAvatarPath = state.existingAvatarPath;
    final bool hasExistingAvatar =
        existingAvatarPath != null && existingAvatarPath.isNotEmpty;
    final bool busy = state.isSaving || _deleting || _picking;
    final Map<String, String> errors = _attemptedSave
        ? draft.validate(DateTime.now()).errors
        : const <String, String>{};
    final Color accent = catThemeColor(
      draft.themeColorIndex,
      isDark: Theme.of(context).brightness == Brightness.dark,
    );
    final bool signedIn = ref.watch(authUserProvider).value != null;
    final CatCloudMetaData? cloudMeta = !signedIn || widget.catId == null
        ? null
        : ref.watch(catCloudMetaProvider(widget.catId!)).value;
    final bool isSharedAdmin =
        signedIn &&
        cloudMeta?.syncedToCloud == true &&
        cloudMeta?.myRole == 'admin';
    return Align(
      alignment: Alignment.topCenter,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 8, 24, 32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Center(child: _avatar(draft, existingAvatarPath, accent)),
              const SizedBox(height: 8),
              Center(
                child: Wrap(
                  alignment: WrapAlignment.center,
                  spacing: 8,
                  children: <Widget>[
                    TextButton.icon(
                      onPressed: busy ? null : () => _pickAvatar(camera: false),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('选择头像'),
                    ),
                    if (_cameraAvailable)
                      TextButton.icon(
                        onPressed: busy
                            ? null
                            : () => _pickAvatar(camera: true),
                        icon: const Icon(Icons.camera_alt_outlined),
                        label: const Text('拍照'),
                      ),
                    if (draft.avatarChange is ReplaceCatAvatar ||
                        draft.avatarChange is KeepCatAvatar &&
                            hasExistingAvatar)
                      TextButton(
                        onPressed: busy
                            ? null
                            : () => _change(
                                (CatDraft d) => d.copyWith(
                                  avatarChange: const RemoveCatAvatar(),
                                ),
                              ),
                        child: const Text('移除头像'),
                      ),
                  ],
                ),
              ),
              if (signedIn)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '猫咪头像会随档案同步，记录照片仍仅保存在本机',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: CreamPalette.of(
                        Theme.of(context).brightness,
                      ).textSecondary,
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              TextField(
                key: const ValueKey<String>('cat-name'),
                controller: _name,
                enabled: !busy,
                textInputAction: TextInputAction.next,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: '名字',
                  helperText: '唯一必填项，其他资料可以以后补充',
                  helperMaxLines: 3,
                  errorText: errors['name'],
                  border: const OutlineInputBorder(),
                ),
                onChanged: (String value) =>
                    _change((CatDraft d) => d.copyWith(name: value)),
              ),
              const SizedBox(height: 20),
              _sectionLabel('性别'),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: <Widget>[
                  for (final (Gender gender, String label)
                      in <(Gender, String)>[
                        (Gender.unknown, '未知'),
                        (Gender.male, '公猫'),
                        (Gender.female, '母猫'),
                      ])
                    ChoiceChip(
                      label: Text(label),
                      selected: draft.gender == gender,
                      onSelected: busy
                          ? null
                          : (_) => _change(
                              (CatDraft d) => d.copyWith(gender: gender),
                            ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              TextField(
                key: const ValueKey<String>('cat-breed'),
                controller: _breed,
                enabled: !busy,
                decoration: const InputDecoration(
                  labelText: '品种（可选）',
                  border: OutlineInputBorder(),
                ),
                onChanged: (String value) =>
                    _change((CatDraft d) => d.copyWith(breed: value)),
              ),
              const SizedBox(height: 16),
              _dateField(
                label: '生日',
                value: draft.birthday,
                error: errors['birthday'],
                busy: busy,
                onChanged: (DateTime? value) =>
                    _change((CatDraft d) => d.copyWith(birthday: value)),
              ),
              const SizedBox(height: 12),
              _dateField(
                label: '领养日期',
                value: draft.adoptedAt,
                error: errors['adoptedAt'],
                busy: busy,
                onChanged: (DateTime? value) =>
                    _change((CatDraft d) => d.copyWith(adoptedAt: value)),
              ),
              const SizedBox(height: 12),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('已绝育'),
                value: draft.isNeutered,
                onChanged: busy
                    ? null
                    : (bool value) => _change(
                        (CatDraft d) => d.copyWith(isNeutered: value),
                      ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: <Widget>[
                    Text(
                      '主题颜色',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      catThemeColorNames[
                          draft.themeColorIndex % catThemeColorNames.length],
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ],
                ),
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: <Widget>[
                  for (int index = 0; index < catThemePalette.length; index++)
                    Semantics(
                      label: '主题颜色 ${index + 1} ${catThemeColorNames[index]}',
                      selected: draft.themeColorIndex == index,
                      button: true,
                      child: IconButton(
                        tooltip:
                            '主题颜色 ${index + 1} · ${catThemeColorNames[index]}',
                        style: IconButton.styleFrom(
                          backgroundColor: catThemeColor(
                            index,
                            isDark:
                                Theme.of(context).brightness == Brightness.dark,
                          ),
                          foregroundColor: const Color(0xFF4A4238),
                          minimumSize: const Size(48, 48),
                        ),
                        onPressed: busy
                            ? null
                            : () => _change(
                                (CatDraft d) =>
                                    d.copyWith(themeColorIndex: index),
                              ),
                        icon: Icon(
                          draft.themeColorIndex == index
                              ? Icons.check
                              : Icons.circle,
                          size: 22,
                        ),
                      ),
                    ),
                ],
              ),
              if (errors['themeColorIndex'] != null)
                _errorText(errors['themeColorIndex']!),
              const SizedBox(height: 28),
              if (state.saveError != null &&
                  state.saveError is! CatDraftValidationException)
                _errorText(_saveErrorMessage(state.saveError!)),
              if (_actionError != null) _errorText(_actionError!),
              FilledButton.icon(
                onPressed: busy ? null : _save,
                style: FilledButton.styleFrom(minimumSize: const Size(0, 52)),
                icon: state.isSaving
                    ? const SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.check),
                label: Text(state.isSaving ? '保存中…' : '保存'),
              ),
              if (widget.catId != null) ...<Widget>[
                const SizedBox(height: 28),
                const Divider(),
                const SizedBox(height: 12),
                TextButton.icon(
                  onPressed: busy
                      ? null
                      : (isSharedAdmin ? _leaveSharedCat : _delete),
                  style: TextButton.styleFrom(
                    foregroundColor: Theme.of(context).colorScheme.error,
                    minimumSize: const Size(0, 48),
                  ),
                  icon: Icon(
                    isSharedAdmin
                        ? Icons.exit_to_app_rounded
                        : Icons.delete_outline,
                  ),
                  label: Text(
                    _deleting
                        ? '正在处理…'
                        : (isSharedAdmin ? '退出共同管理' : '删除猫咪'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _sectionLabel(String label) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Text(label, style: Theme.of(context).textTheme.titleSmall),
  );

  Widget _errorText(String message) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Semantics(
      liveRegion: true,
      child: Text(
        message,
        style: TextStyle(color: Theme.of(context).colorScheme.error),
      ),
    ),
  );

  String _saveErrorMessage(Object error) {
    if (error is WebPersistenceUnavailable) return error.message;
    if (error is CatProfileException &&
        error.cause is WebPersistenceUnavailable) {
      return (error.cause as WebPersistenceUnavailable).message;
    }
    return '保存失败，资料已保留，请重试';
  }

  Widget _avatar(CatDraft draft, String? existingAvatarPath, Color accent) {
    final Widget fallback = Center(
      child: draft.name.trim().isEmpty
          ? Icon(
              Icons.pets,
              size: 40,
              color: Theme.of(context).colorScheme.onSurface,
            )
          : Text(
              draft.name.trim().characters.first,
              style: Theme.of(context).textTheme.headlineLarge,
            ),
    );
    Widget content = fallback;
    if (draft.avatarChange case ReplaceCatAvatar(:final photo)) {
      content = Image.memory(
        photo.bytes,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => fallback,
      );
    } else if (draft.avatarChange is KeepCatAvatar &&
        existingAvatarPath != null &&
        existingAvatarPath.isNotEmpty) {
      final AsyncValue<Uint8List?> bytes = ref.watch(
        storedPhotoBytesProvider(existingAvatarPath),
      );
      content = bytes.when(
        data: (Uint8List? value) => value == null
            ? fallback
            : Image.memory(
                value,
                fit: BoxFit.cover,
                errorBuilder: (_, _, _) => fallback,
              ),
        error: (_, _) => fallback,
        loading: () => fallback,
      );
    }
    return Semantics(
      label: '猫咪头像',
      image: true,
      child: Container(
        width: 104,
        height: 104,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: accent.withValues(alpha: 0.3),
          shape: BoxShape.circle,
        ),
        child: content,
      ),
    );
  }

  Widget _dateField({
    required String label,
    required DateTime? value,
    required String? error,
    required bool busy,
    required ValueChanged<DateTime?> onChanged,
  }) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: <Widget>[
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: <Widget>[
            Expanded(
              child: OutlinedButton(
                onPressed: busy ? null : () => _chooseDate(value, onChanged),
                style: OutlinedButton.styleFrom(
                  alignment: Alignment.centerLeft,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 14,
                  ),
                ),
                child: Text(
                  '$label  ${value == null ? '未填写' : _dateLabel(value)}',
                ),
              ),
            ),
            if (value != null)
              IconButton(
                tooltip: '清除$label',
                onPressed: busy ? null : () => onChanged(null),
                icon: const Icon(Icons.close),
              ),
          ],
        ),
        if (error != null) _errorText(error),
      ],
    );
  }

  static String _dateLabel(DateTime value) =>
      '${value.year}年${value.month}月${value.day}日';

  Future<void> _chooseDate(
    DateTime? current,
    ValueChanged<DateTime?> onChanged,
  ) async {
    final DateTime now = DateTime.now();
    final DateTime today = DateTime(now.year, now.month, now.day);
    final DateTime first = DateTime(1900);
    final DateTime initial = current == null || current.isAfter(today)
        ? today
        : current.isBefore(first)
        ? first
        : current;
    final DateTime? value = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: first,
      lastDate: today,
      helpText: '选择日期',
      cancelText: '取消',
      confirmText: '确定',
      fieldLabelText: '输入日期',
      fieldHintText: '年/月/日',
      errorFormatText: '日期格式无效',
      errorInvalidText: '日期超出可选范围',
    );
    if (value != null && mounted) onChanged(value);
  }

  bool get _cameraAvailable =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<void> _pickAvatar({required bool camera}) async {
    if (_picking || _deleting) return;
    setState(() {
      _picking = true;
      _actionError = null;
    });
    try {
      final PhotoStore photos = ref.read(photoStoreProvider);
      PendingPhoto? photo;
      if (camera) {
        photo = await photos.pickCamera();
      } else {
        final List<PendingPhoto> selected = await photos.pickGallery(
          maxCount: 1,
        );
        if (selected.isNotEmpty) photo = selected.first;
      }
      if (!mounted || photo == null) return;
      final PendingPhoto? cropped = await Navigator.of(context)
          .push<PendingPhoto>(
            MaterialPageRoute<PendingPhoto>(
              builder: (_) => AvatarCropPage(photo: photo!),
            ),
          );
      if (!mounted || cropped == null) return;
      _change(
        (CatDraft d) => d.copyWith(avatarChange: ReplaceCatAvatar(cropped)),
      );
    } on Object {
      if (mounted) setState(() => _actionError = '无法选择图片，请检查权限后重试');
    } finally {
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _save() async {
    final CatEditorState? currentState = ref
        .read(catEditorControllerProvider(widget.catId))
        .value;
    if (_deleting || _picking || currentState?.isSaving == true) {
      return;
    }
    final Object? previousError = currentState?.saveError;
    if (previousError is WebPersistenceUnavailable ||
        (previousError is CatProfileException &&
            previousError.cause is WebPersistenceUnavailable)) {
      ref.invalidate(databaseProvider);
    }
    setState(() {
      _attemptedSave = true;
      _actionError = null;
    });
    FocusManager.instance.primaryFocus?.unfocus();
    final Cat? cat = await _controller.save(today: DateTime.now());
    if (!mounted || cat == null) return;
    if (widget.catId == null) {
      ref.read(selectedCatIdProvider.notifier).select(cat.id);
      if (context.canPop()) {
        context.pushReplacement('/cats/${Uri.encodeComponent(cat.id)}');
      } else {
        context.go('/cats/${Uri.encodeComponent(cat.id)}');
      }
      return;
    }
    if (context.canPop()) {
      context.pop();
    } else {
      context.go('/cats/${Uri.encodeComponent(cat.id)}');
    }
  }

  Future<void> _delete() async {
    if (_deleting || widget.catId == null) return;
    bool deleted = false;
    setState(() {
      _deleting = true;
      _actionError = null;
    });
    try {
      final service = ref.read(catProfileServiceProvider);
      final CatDeletionPreview preview = await service.deletionPreview(
        widget.catId!,
      );
      if (!mounted) return;
      final CatCloudMetaData? cloudMeta = ref
          .read(catCloudMetaProvider(widget.catId!))
          .value;
      final bool isSyncedOwner = cloudMeta?.syncedToCloud == true;
      final bool? confirmed = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('删除猫咪？'),
          content: SingleChildScrollView(
            child: Text(
              '将同时删除 ${preview.recordCount} 条记录。\n'
              '猫咪资料、记录、磁贴、提醒和图片均无法在应用中恢复。'
              '${isSyncedOwner ? '\n\n此猫咪已开启云同步，删除后将同步移除所有共同管理员的这只猫咪数据。' : ''}',
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('取消'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('确认删除'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;
      final List<Cat> before = await ref.read(catsProvider.future);
      final String? selectedBefore = ref.read(selectedCatIdProvider);
      final int deletedIndex = before.indexWhere(
        (Cat cat) => cat.id == widget.catId,
      );
      await service.delete(widget.catId!);
      deleted = true;
      if (!mounted) return;
      ref.read(tileEditModeProvider.notifier).exit();
      final List<Cat> remaining = before
          .where((Cat cat) => cat.id != widget.catId)
          .toList();
      if (remaining.isEmpty) {
        ref.read(selectedCatIdProvider.notifier).clear();
      } else if (selectedBefore == widget.catId ||
          selectedBefore == null && deletedIndex == 0) {
        ref
            .read(selectedCatIdProvider.notifier)
            .select(remaining[deletedIndex.clamp(0, remaining.length - 1)].id);
      }
      context.go('/');
    } on Object {
      if (mounted) setState(() => _actionError = '删除失败，资料已保留，请重试');
    } finally {
      if (mounted && !deleted) setState(() => _deleting = false);
    }
  }

  Future<void> _leaveSharedCat() async {
    if (_deleting || widget.catId == null) return;
    final bool? confirmed = await showDialog<bool>(
      context: context,
      builder: (BuildContext dialogContext) => AlertDialog(
        title: const Text('退出共同管理？'),
        content: const Text(
          '退出后这只猫咪将从你的列表移除，不会影响创建者及其他共同管理员的数据。',
        ),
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
            child: const Text('确认退出'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    bool left = false;
    setState(() {
      _deleting = true;
      _actionError = null;
    });
    try {
      final List<Cat> before = await ref.read(catsProvider.future);
      final String? selectedBefore = ref.read(selectedCatIdProvider);
      final int removedIndex = before.indexWhere(
        (Cat cat) => cat.id == widget.catId,
      );
      await ref.read(syncEngineProvider).leaveSharedCat(widget.catId!);
      left = true;
      if (!mounted) return;
      ref.read(tileEditModeProvider.notifier).exit();
      final List<Cat> remaining = before
          .where((Cat cat) => cat.id != widget.catId)
          .toList();
      if (remaining.isEmpty) {
        ref.read(selectedCatIdProvider.notifier).clear();
      } else if (selectedBefore == widget.catId ||
          selectedBefore == null && removedIndex == 0) {
        ref
            .read(selectedCatIdProvider.notifier)
            .select(remaining[removedIndex.clamp(0, remaining.length - 1)].id);
      }
      context.go('/');
    } on Object catch (error) {
      if (mounted) setState(() => _actionError = mapCloudErrorMessage(error));
    } finally {
      if (mounted && !left) setState(() => _deleting = false);
    }
  }

  Future<void> _leave() async {
    if (_confirmingLeave) return;
    final CatDraft? current =
        ref.read(catEditorControllerProvider(widget.catId)).value?.draft;
    final CatDraft? initial = _initialDraft;
    if (current != null && initial != null && !_sameDraft(current, initial)) {
      setState(() => _confirmingLeave = true);
      final bool? discard = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('放弃未保存的更改？'),
          content: const Text('离开后，本次修改将不会保存。'),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('继续编辑'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('放弃更改'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      setState(() => _confirmingLeave = false);
      if (discard != true) return;
    }
    if (context.canPop()) {
      context.pop();
    } else if (widget.catId == null) {
      context.go('/');
    } else {
      context.go('/cats/${Uri.encodeComponent(widget.catId!)}');
    }
  }

  bool _sameDraft(CatDraft first, CatDraft second) {
    final String firstBreed = first.breed?.trim() ?? '';
    final String secondBreed = second.breed?.trim() ?? '';
    if (first.name != second.name ||
        first.gender != second.gender ||
        first.isNeutered != second.isNeutered ||
        first.themeColorIndex != second.themeColorIndex ||
        first.birthday != second.birthday ||
        firstBreed != secondBreed ||
        first.adoptedAt != second.adoptedAt) {
      return false;
    }
    final CatAvatarChange firstAvatar = first.avatarChange;
    final CatAvatarChange secondAvatar = second.avatarChange;
    if (widget.catId == null) {
      final bool firstEmpty =
          firstAvatar is KeepCatAvatar || firstAvatar is RemoveCatAvatar;
      final bool secondEmpty =
          secondAvatar is KeepCatAvatar || secondAvatar is RemoveCatAvatar;
      if (firstEmpty && secondEmpty) return true;
    }
    if (firstAvatar is KeepCatAvatar) return secondAvatar is KeepCatAvatar;
    if (firstAvatar is RemoveCatAvatar) return secondAvatar is RemoveCatAvatar;
    return firstAvatar is ReplaceCatAvatar &&
        secondAvatar is ReplaceCatAvatar &&
        firstAvatar.photo == secondAvatar.photo;
  }
}
