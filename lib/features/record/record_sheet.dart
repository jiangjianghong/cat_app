import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/colors.dart';
import '../../core/theme/motion.dart';
import '../../core/widgets/paw_particles.dart';
import '../../core/widgets/paw_toast.dart';
import '../../core/widgets/wheel_picker.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/db/database.dart';
import '../../data/models/record_draft.dart';
import '../../data/models/record_type.dart';
import '../../data/photo/photo_store.dart';
import '../../data/providers.dart';
import '../../data/services/record_form_controller.dart';
import '../../data/services/record_submission_service.dart';
import '../cat/widgets/stored_photo.dart';
import '../home/drawer_motion.dart';
import '../home/tile_presentation.dart';
import '../reminders/reminder_rule_editor.dart';
import '../settings/app_settings.dart';
import 'forms/chips_form.dart';
import 'forms/composite_form.dart';
import 'forms/food_form.dart';
import 'forms/narrative_form.dart';
import 'forms/numeric_form.dart';
import 'forms/segmented_form.dart';
import 'forms/time_only_form.dart';
import 'record_sheet_motion.dart';

const _saveCheckDuration = Duration(milliseconds: 160);
const _saveReturnDuration = Duration(milliseconds: 240);
const _saveParticleDuration = Duration(milliseconds: 260);

final _recentTextValuesProvider = StreamProvider.autoDispose
    .family<List<String>, ({String catId, RecordType type})>(
      (Ref ref, ({String catId, RecordType type}) key) => ref
          .watch(recordRepositoryProvider)
          .watchRecentTextValues(key.catId, key.type),
    );

Future<void> showRecordSheet(
  BuildContext context, {
  required String catId,
  required RecordType type,
  Rect? sourceRect,
  CatRecord? editingRecord,
  double? lastNumericValue,
  bool focusHomeBackdrop = false,
}) async {
  final DateTime initialNow = DateTime.now();
  final ModalRoute<dynamic>? originRoute = ModalRoute.of(context);
  final ValueListenable<TickerModeData> sourceTickerMode =
      TickerMode.getValuesNotifier(context);
  final NavigatorState navigator = Navigator.of(context);
  final OverlayState overlay = navigator.overlay!;
  final RenderBox overlayBox = overlay.context.findRenderObject()! as RenderBox;
  final Offset origin = overlayBox.localToGlobal(Offset.zero);
  final ProviderContainer container = ProviderScope.containerOf(
    context,
    listen: false,
  );
  final _RecordSheetRoute route = _RecordSheetRoute(
    catId: catId,
    type: type,
    initialNow: initialNow,
    sourceRect: sourceRect?.shift(-origin),
    editingRecord: editingRecord,
    lastNumericValue: lastNumericValue,
    reducedMotion: MediaQuery.disableAnimationsOf(context),
    barrierLabel: MaterialLocalizations.of(context).modalBarrierDismissLabel,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    presentation: container.read(tilePresentationProvider),
    drawerMotion: focusHomeBackdrop ? container.read(drawerMotionProvider) : null,
  );
  bool sourceActive() =>
      context.mounted &&
      overlay.mounted &&
      originRoute?.isCurrent != false &&
      sourceTickerMode.value.enabled;
  try {
    await navigator.push<void>(route);
    await route.completed;
    if (!context.mounted) return;
    final animate =
        editingRecord == null &&
        sourceActive() &&
        route.saved &&
        !route.reducedMotion &&
        !MediaQuery.disableAnimationsOf(context);
    final presented = route.releasePresentation(animate: animate);
    if (!animate) return;
    final visible = await presented;
    if (!context.mounted ||
        !visible ||
        !sourceActive() ||
        MediaQuery.disableAnimationsOf(context)) {
      return;
    }
  } finally {
    route.cancelPresentation();
  }
  final Offset center =
      route.sourceRect?.center ??
      Offset(overlayBox.size.width / 2, overlayBox.size.height - 72);
  late final OverlayEntry burst;
  burst = OverlayEntry(
    builder: (BuildContext overlayContext) => Positioned(
      left: center.dx - 110,
      top: center.dy - 110,
      width: 220,
      height: 220,
      child: PawParticles(
        duration: _saveParticleDuration,
        sourceTickerMode: sourceTickerMode,
        isActive: sourceActive,
        onCompleted: () {
          if (burst.mounted) burst.remove();
          burst.dispose();
        },
      ),
    ),
  );
  overlay.insert(burst);
}

class RecordSheet extends ConsumerStatefulWidget {
  const RecordSheet({
    required this.catId,
    required this.type,
    required this.initialNow,
    this.sourceRect,
    this.editingRecord,
    this.lastNumericValue,
    super.key,
  }) : _hostRoute = null;

  const RecordSheet._hosted({
    required this.catId,
    required this.type,
    required this.initialNow,
    required _RecordSheetRoute route,
    this.editingRecord,
    this.lastNumericValue,
  }) : sourceRect = null,
       _hostRoute = route;

  final String catId;
  final RecordType type;
  final DateTime initialNow;
  final Rect? sourceRect;
  final CatRecord? editingRecord;
  final double? lastNumericValue;
  final _RecordSheetRoute? _hostRoute;

  @override
  ConsumerState<RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends ConsumerState<RecordSheet>
    with SingleTickerProviderStateMixin {
  bool _customDate = false;
  bool _showNote = false;
  bool _showPhotos = false;
  bool _picking = false;
  bool _saving = false;
  bool _saved = false;
  bool _openingReminder = false;
  bool _reduceMotion = false;
  String? _errorMessage;
  late final TextEditingController _noteController = TextEditingController();
  late final AnimationController _success = AnimationController(
    vsync: this,
    duration: _saveCheckDuration,
  );
  // Each mounted sheet owns one draft, even when another sheet has the same cat.
  late RecordFormArgs _args = RecordFormArgs(
    catId: widget.catId,
    type: widget.type,
    initialNow: widget.initialNow,
    initialRecord: widget.editingRecord,
  );

  @override
  void initState() {
    super.initState();
    final CatRecord? editing = widget.editingRecord;
    if (editing != null) {
      final RecordDraft initial = RecordDraft.fromRecord(editing);
      if (initial.note != null) {
        _showNote = true;
        _noteController.text = initial.note!;
      }
      if (initial.existingPhotoPaths.isNotEmpty) {
        _showPhotos = true;
      }
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.disableAnimationsOf(context);
    if (_reduceMotion && _saved) _success.value = 1;
  }

  @override
  void didUpdateWidget(covariant RecordSheet oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.catId == widget.catId &&
        oldWidget.type == widget.type &&
        oldWidget.editingRecord?.id == widget.editingRecord?.id) {
      return;
    }
    _args = RecordFormArgs(
      catId: widget.catId,
      type: widget.type,
      initialNow: widget.initialNow,
      initialRecord: widget.editingRecord,
    );
    _customDate = false;
    final CatRecord? editing = widget.editingRecord;
    if (editing != null) {
      final RecordDraft initial = RecordDraft.fromRecord(editing);
      _showNote = initial.note != null;
      _noteController.text = initial.note ?? '';
      _showPhotos = initial.existingPhotoPaths.isNotEmpty;
    } else {
      _showNote = false;
      _noteController.clear();
      _showPhotos = false;
    }
    _picking = false;
    _saving = false;
    _saved = false;
    _errorMessage = null;
    _success.value = 0;
  }

  void _clearError() {
    if (_errorMessage != null) setState(() => _errorMessage = null);
  }

  void _showError(String message) {
    if (!mounted) return;
    setState(() => _errorMessage = message);
  }

  @override
  void dispose() {
    _noteController.dispose();
    _success.dispose();
    super.dispose();
  }

  RecordFormController get _controller =>
      ref.read(recordFormProvider(_args).notifier);

  Future<void> _openReminderConfig() async {
    if (_openingReminder || _saving || _saved) return;
    setState(() => _openingReminder = true);
    try {
      final ReminderRule? rule = await ref
          .read(reminderRepositoryProvider)
          .watchRule(widget.catId, widget.type)
          .first;
      final List<CatRecord> recent = await ref
          .read(recordRepositoryProvider)
          .watchRecent(widget.catId, widget.type, limit: 1)
          .first;
      final List<Cat> cats =
          ref.read(catsProvider).value ??
          await ref.read(catRepositoryProvider).watchAll().first;
      if (!mounted) return;
      final DateTime? latest = recent.isEmpty
          ? null
          : DateTime.fromMillisecondsSinceEpoch(recent.first.occurredAt);
      final bool? updated = await showReminderRuleEditor(
        context,
        catId: widget.catId,
        type: widget.type,
        rule: rule,
        latestOccurredAt: latest,
        totalCatCount: math.max(1, cats.length),
      );
      if (updated == true && mounted) {
        showPawToast(context, '已更新${widget.type.label}周期设置');
      }
    } on Object {
      if (mounted) _showError('暂时无法打开周期设置，请稍后重试');
    } finally {
      if (mounted) setState(() => _openingReminder = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final RecordDraft draft = ref.watch(recordFormProvider(_args));
    final bool locked = draft.isSubmitting || _saved;
    final bool isEditing = draft.isEditing;
    final Widget contents = Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onVerticalDragStart: locked ? null : widget._hostRoute?.startDrag,
          onVerticalDragUpdate: locked ? null : widget._hostRoute?.updateDrag,
          onVerticalDragEnd: locked ? null : widget._hostRoute?.endDrag,
          onVerticalDragCancel: locked ? null : widget._hostRoute?.cancelDrag,
          child: SizedBox(
            height: 22,
            width: double.infinity,
            child: Center(
              child: Container(
                width: 42,
                height: 4,
                decoration: BoxDecoration(
                  color: Theme.of(context).dividerColor,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: <Widget>[
            Icon(
              widget.type.icon,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                isEditing ? '编辑${widget.type.label}' : widget.type.label,
                style: Theme.of(context).textTheme.titleLarge,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            if (widget.type.display == TileDisplayKind.schedule)
              TextButton.icon(
                key: const ValueKey<String>('record-sheet-reminder'),
                style: TextButton.styleFrom(
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                ),
                onPressed: locked || _openingReminder
                    ? null
                    : _openReminderConfig,
                icon: const Icon(Icons.schedule_outlined, size: 16),
                label: const Text('周期设置'),
              ),
          ],
        ),
        const SizedBox(height: 20),
        AbsorbPointer(
          absorbing: locked,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              RecordElasticSize(
                child: KeyedSubtree(
                  key: ObjectKey(_args),
                  child: _buildBody(draft),
                ),
              ),
              const SizedBox(height: 18),
              _DateSection(
                value: draft.occurredAt,
                initialNow: widget.initialNow,
                custom: _customDate,
                expandedTime: widget.type.requiresExpandedTime || isEditing,
                onChanged: (DateTime value) {
                  _clearError();
                  _controller.setOccurredAt(value);
                },
                onCustomChanged: () =>
                    setState(() => _customDate = !_customDate),
              ),
              const SizedBox(height: 12),
              _buildNote(draft),
              const SizedBox(height: 8),
              _buildPhotos(draft),
            ],
          ),
        ),
        if (_errorMessage case final String message) ...<Widget>[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Icon(
                  Icons.error_outline,
                  size: 18,
                  color: Theme.of(context).colorScheme.error,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    message,
                    key: const ValueKey<String>('record-sheet-error'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 18),
        _SaveButton(
          label: isEditing ? '保存修改' : '保存',
          submitting: draft.isSubmitting,
          success: _saved,
          progress: _success,
          onPressed: draft.isSubmitting || _saved ? null : _save,
        ),
        if (draft.isSubmitting) const SizedBox(height: 8),
        if (draft.isSubmitting) const Center(child: Text('正在保存…')),
      ],
    );
    final double bottomSafe = widget._hostRoute != null
        ? MediaQuery.paddingOf(context).bottom
        : 0;
    final Widget panel = Material(
      type: MaterialType.transparency,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 760),
        child: SingleChildScrollView(
          keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
          padding: EdgeInsets.fromLTRB(20, 4, 20, 20 + bottomSafe),
          child: contents,
        ),
      ),
    );
    if (widget._hostRoute != null) return panel;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          bottom: MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          ),
          child: panel,
        ),
      ),
    );
  }

  Widget _buildBody(RecordDraft draft) {
    void changed(RecordDraft next) {
      _clearError();
      ref.read(recordFormProvider(_args).notifier).replaceDraft(next);
    }

    if (widget.type == RecordType.foodChange) {
      final List<String> favoriteBrands =
          ref.watch(appSettingsProvider).value?.favoriteFoodBrands ??
          const <String>[];
      final List<String> recentBrands =
          ref
              .watch(
                _recentTextValuesProvider((
                  catId: widget.catId,
                  type: widget.type,
                )),
              )
              .value ??
          const <String>[];
      return FoodForm(
        draft: draft,
        favoriteBrands: favoriteBrands,
        recentBrands: recentBrands,
        onChanged: changed,
        onAddFavoriteBrand: (String brand) async {
          await ref
              .read(appSettingsProvider.notifier)
              .addFavoriteFoodBrand(brand);
          if (mounted &&
              ref
                      .read(appSettingsProvider)
                      .value
                      ?.favoriteFoodBrands
                      .contains(brand) ==
                  true) {
            showPawToast(context, '已将「$brand」添加到常用品牌');
          }
        },
        onRemoveFavoriteBrand: (String brand) async {
          await ref
              .read(appSettingsProvider.notifier)
              .removeFavoriteFoodBrand(brand);
        },
      );
    }

    return switch (widget.type.form) {
      RecordFormKind.numeric => NumericForm(
        draft: draft,
        lastValue: draft.isEditing ? null : widget.lastNumericValue,
        onChanged: changed,
      ),
      RecordFormKind.chips => ChipsForm(
        draft: draft,
        suggestions:
            ref
                .watch(
                  _recentTextValuesProvider((
                    catId: widget.catId,
                    type: widget.type,
                  )),
                )
                .value ??
            const <String>[],
        onChanged: changed,
      ),
      RecordFormKind.segmented => SegmentedForm(
        draft: draft,
        onChanged: changed,
      ),
      RecordFormKind.timeOnly => TimeOnlyForm(draft: draft, onChanged: changed),
      RecordFormKind.narrative => NarrativeForm(
        draft: draft,
        onChanged: changed,
      ),
      RecordFormKind.composite => CompositeForm(
        draft: draft,
        onChanged: changed,
      ),
    };
  }

  Widget _buildNote(RecordDraft draft) {
    if (!_showNote) {
      return TextButton.icon(
        onPressed: () => setState(() => _showNote = true),
        icon: const Icon(Icons.edit_outlined),
        label: const Text('添加备注'),
      );
    }
    return TextField(
      controller: _noteController,
      maxLines: 2,
      onChanged: _controller.setNote,
      decoration: const InputDecoration(hintText: '写点备注'),
    );
  }

  Widget _buildPhotos(RecordDraft draft) {
    if (!widget.type.allowsPhotos) return const SizedBox.shrink();
    final bool cameraAvailable =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    final int total = draft.totalPhotoCount;
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        TextButton.icon(
          onPressed: total >= 6
              ? null
              : () => setState(() => _showPhotos = !_showPhotos),
          icon: const Icon(Icons.photo_outlined),
          label: Text('添加照片${total == 0 ? '' : ' ($total/6)'}'),
        ),
        if (_showPhotos || total > 0) ...<Widget>[
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: _picking || total >= 6 ? null : _pickGallery,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('相册'),
              ),
              if (cameraAvailable)
                OutlinedButton.icon(
                  onPressed: _picking || total >= 6 ? null : _pickCamera,
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('相机'),
                ),
            ],
          ),
          if (ref.watch(authUserProvider).value != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                '照片仅保存在本机，不会上传云端',
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  color: palette.textSecondary,
                ),
              ),
            ),
          if (total > 0) ...<Widget>[
            const SizedBox(height: 10),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: <Widget>[
                for (int i = 0; i < draft.existingPhotoPaths.length; i++)
                  _PhotoThumbnailTile(
                    key: ValueKey<String>(
                      'existing-photo-$i-${draft.existingPhotoPaths[i]}',
                    ),
                    palette: palette,
                    label: '移除已有照片 ${i + 1}',
                    onRemove: () {
                      _clearError();
                      _controller.removeExistingPhoto(i);
                    },
                    child: StoredPhoto(path: draft.existingPhotoPaths[i]),
                  ),
                for (int i = 0; i < draft.pendingPhotos.length; i++)
                  _PhotoThumbnailTile(
                    key: ValueKey<String>(
                      'pending-photo-$i-${draft.pendingPhotos[i].sourceName}',
                    ),
                    palette: palette,
                    label: '移除照片 ${draft.pendingPhotos[i].sourceName}',
                    onRemove: () {
                      _clearError();
                      _controller.removePendingPhoto(i);
                    },
                    child: draft.pendingPhotos[i].bytes.isEmpty
                        ? _PendingPhotoFallback(
                            name: draft.pendingPhotos[i].sourceName,
                            palette: palette,
                          )
                        : Image.memory(
                            draft.pendingPhotos[i].bytes,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => _PendingPhotoFallback(
                              name: draft.pendingPhotos[i].sourceName,
                              palette: palette,
                            ),
                          ),
                  ),
              ],
            ),
          ],
        ],
      ],
    );
  }

  Future<void> _pickGallery() async {
    if (_picking || _saving || _saved) return;
    final RecordFormArgs pickingArgs = _args;
    final RecordDraft draft = ref.read(recordFormProvider(_args));
    final int remaining = 6 - draft.totalPhotoCount;
    if (remaining <= 0) return;
    setState(() {
      _picking = true;
      _errorMessage = null;
    });
    try {
      final List<PendingPhoto> photos = await ref
          .read(photoStoreProvider)
          .pickGallery(maxCount: remaining);
      if (!mounted || pickingArgs != _args) return;
      _controller.addPendingPhotos(photos);
    } on PlatformException catch (error) {
      if (mounted && pickingArgs == _args) {
        final String code = error.code.toLowerCase();
        if (code == 'already_active') return;
        final bool denied =
            code.contains('denied') || code.contains('permission');
        _showError(denied ? '未获得照片权限，可在系统设置中开启' : '无法读取所选照片，请重试');
      }
    } catch (_) {
      if (mounted && pickingArgs == _args) {
        _showError('未获得照片权限，可在系统设置中开启');
      }
    } finally {
      if (mounted && pickingArgs == _args) {
        setState(() => _picking = false);
      }
    }
  }

  Future<void> _pickCamera() async {
    if (_picking || _saving || _saved) return;
    final RecordFormArgs pickingArgs = _args;
    final RecordDraft draft = ref.read(recordFormProvider(_args));
    if (draft.totalPhotoCount >= 6) return;
    setState(() {
      _picking = true;
      _errorMessage = null;
    });
    try {
      final PendingPhoto? photo = await ref
          .read(photoStoreProvider)
          .pickCamera();
      if (!mounted || pickingArgs != _args) return;
      if (photo != null) {
        _controller.addPendingPhotos(<PendingPhoto>[photo]);
      }
    } on PlatformException catch (error) {
      if (mounted && pickingArgs == _args) {
        final String code = error.code.toLowerCase();
        if (code == 'already_active') return;
        final bool denied =
            code.contains('denied') || code.contains('permission');
        _showError(denied ? '未获得相机权限，可在系统设置中开启' : '无法打开相机，请重试');
      }
    } catch (_) {
      if (mounted && pickingArgs == _args) {
        _showError('未获得相机权限，可在系统设置中开启');
      }
    } finally {
      if (mounted && pickingArgs == _args) {
        setState(() => _picking = false);
      }
    }
  }

  Future<void> _save() async {
    if (_saving || _saved) return;
    _saving = true;
    _clearError();
    final ModalRoute<dynamic>? route = ModalRoute.of(context);
    final RecordFormArgs submittedArgs = _args;
    final hosted = widget._hostRoute;
    hosted?.setSubmitting(true);
    if (widget.editingRecord == null) {
      hosted?.holdPresentation();
    }
    try {
      await _controller.submit();
      if (!mounted || route?.isCurrent == false || submittedArgs != _args) {
        return;
      }
      setState(() => _saved = true);
      if (!_reduceMotion) {
        try {
          await _success.forward().orCancel;
        } on TickerCanceled {
          if (!mounted) return;
          _success.value = 1;
        }
      }
      if (mounted && route?.isCurrent != false && submittedArgs == _args) {
        widget._hostRoute?.finishSuccess(reducedMotion: _reduceMotion);
        Navigator.of(context).pop();
      }
    } on RecordValidationException catch (error) {
      if (mounted && route?.isCurrent != false && submittedArgs == _args) {
        _showError(error.validation.errors.values.first);
      }
    } on RecordSubmissionException catch (error) {
      if (mounted && route?.isCurrent != false && submittedArgs == _args) {
        final Object cause = error.cause;
        _showError(
          cause is PhotoDecodeException ? cause.toString() : '保存失败，请重试',
        );
      }
    } on Object {
      if (mounted && route?.isCurrent != false && submittedArgs == _args) {
        _showError('保存失败，请重试');
      }
    } finally {
      hosted?.setSubmitting(false);
      if (hosted?.saved != true) hosted?.cancelPresentation();
      _saving = false;
    }
  }
}

class _PhotoThumbnailTile extends StatelessWidget {
  const _PhotoThumbnailTile({
    required this.palette,
    required this.label,
    required this.onRemove,
    required this.child,
    super.key,
  });

  final CreamPalette palette;
  final String label;
  final VoidCallback onRemove;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      clipBehavior: Clip.none,
      children: <Widget>[
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox.square(
            dimension: 68,
            child: ColoredBox(color: palette.surfaceVariant, child: child),
          ),
        ),
        Positioned(
          top: -6,
          right: -6,
          child: Semantics(
            button: true,
            label: label,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onRemove,
              child: Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: palette.textPrimary,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: Icon(Icons.close, size: 14, color: palette.surface),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _PendingPhotoFallback extends StatelessWidget {
  const _PendingPhotoFallback({required this.name, required this.palette});

  final String name;
  final CreamPalette palette;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(6),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: <Widget>[
          Icon(Icons.image_outlined, size: 20, color: palette.textSecondary),
          const SizedBox(height: 4),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 10, color: palette.textSecondary),
          ),
        ],
      ),
    );
  }
}

class _DateSection extends StatelessWidget {
  const _DateSection({
    required this.value,
    required this.initialNow,
    required this.custom,
    required this.expandedTime,
    required this.onChanged,
    required this.onCustomChanged,
  });

  final DateTime value;
  final DateTime initialNow;
  final bool custom;
  final bool expandedTime;
  final ValueChanged<DateTime> onChanged;
  final VoidCallback onCustomChanged;

  Future<void> _pickTime(BuildContext context) async {
    final TimeOfDay? picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: value.hour, minute: value.minute),
      initialEntryMode: TimePickerEntryMode.input,
      helpText: '选择记录时间',
      confirmText: '确定',
      cancelText: '取消',
      builder: (BuildContext context, Widget? child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true),
        child: child!,
      ),
    );
    if (picked == null) return;
    onChanged(
      DateTime(
        value.year,
        value.month,
        value.day,
        picked.hour,
        picked.minute,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final DateTime realNow = DateTime.now();
    final DateTime effectiveNow = realNow.isAfter(initialNow)
        ? realNow
        : initialNow;
    DateTime dateFor(int daysAgo) => DateTime(
      effectiveNow.year,
      effectiveNow.month,
      effectiveNow.day - daysAgo,
      value.hour,
      value.minute,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: <Widget>[
            for (final (String label, int days) in <(String, int)>[
              ('今天', 0),
              ('昨天', 1),
              ('前天', 2),
            ])
              ChoiceChip(
                label: Text(label),
                selected:
                    value.year == dateFor(days).year &&
                    value.month == dateFor(days).month &&
                    value.day == dateFor(days).day,
                onSelected: (_) => onChanged(dateFor(days)),
              ),
            ChoiceChip(
              label: const Text('自定义'),
              selected: custom,
              onSelected: (_) => onCustomChanged(),
            ),
            if (expandedTime || custom)
              ActionChip(
                key: const ValueKey<String>('record-time-picker'),
                avatar: const Icon(Icons.access_time, size: 16),
                label: Text(
                  '时间 ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}',
                ),
                onPressed: () => _pickTime(context),
              ),
          ],
        ),
        RecordElasticSize(
          child: custom
              ? TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: 1),
                  duration: MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : const Duration(milliseconds: 650),
                  curve: const RecordSpringCurve(),
                  builder:
                      (BuildContext context, double progress, Widget? child) =>
                          Transform.translate(
                            offset: Offset(0, -12 * (1 - progress)),
                            child: Opacity(
                              opacity: progress.clamp(0, 1),
                              child: child,
                            ),
                          ),
                  child: Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: _DateWheels(
                      value: value,
                      initialNow: initialNow,
                      onChanged: onChanged,
                    ),
                  ),
                )
              : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

class _DateWheels extends StatelessWidget {
  const _DateWheels({
    required this.value,
    required this.initialNow,
    required this.onChanged,
  });

  final DateTime value;
  final DateTime initialNow;
  final ValueChanged<DateTime> onChanged;

  @override
  Widget build(BuildContext context) {
    final DateTime realNow = DateTime.now();
    final DateTime effectiveNow = realNow.isAfter(initialNow)
        ? realNow
        : initialNow;
    final int minYear = math.min(2000, effectiveNow.year);
    final int year = value.year.clamp(minYear, effectiveNow.year);
    final int monthLimit = year == effectiveNow.year ? effectiveNow.month : 12;
    final int month = value.month.clamp(1, monthLimit);
    final int dayLimit = _daysInMonth(year, month).clamp(
      1,
      year == effectiveNow.year && month == effectiveNow.month
          ? effectiveNow.day
          : 31,
    );
    final int day = value.day.clamp(1, dayLimit);
    DateTime setDate({int? nextYear, int? nextMonth, int? nextDay}) {
      final int y = (nextYear ?? year).clamp(minYear, effectiveNow.year);
      final int mLimit = y == effectiveNow.year ? effectiveNow.month : 12;
      final int m = (nextMonth ?? month).clamp(1, mLimit);
      final int dLimit = _daysInMonth(y, m).clamp(
        1,
        y == effectiveNow.year && m == effectiveNow.month
            ? effectiveNow.day
            : 31,
      );
      final int d = (nextDay ?? day).clamp(1, dLimit);
      return DateTime(y, m, d, value.hour, value.minute);
    }

    return Center(
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            WheelPicker(
              values: <String>[
                for (int y = minYear; y <= effectiveNow.year; y++) '$y',
              ],
              value: year - minYear,
              label: '年份',
              onChanged: (int index) =>
                  onChanged(setDate(nextYear: minYear + index)),
            ),
            const Text('年'),
            WheelPicker(
              values: <String>[for (int m = 1; m <= monthLimit; m++) '$m'],
              value: month - 1,
              label: '月份',
              onChanged: (int index) => onChanged(setDate(nextMonth: index + 1)),
            ),
            const Text('月'),
            WheelPicker(
              values: <String>[for (int d = 1; d <= dayLimit; d++) '$d'],
              value: day - 1,
              label: '日期',
              onChanged: (int index) => onChanged(setDate(nextDay: index + 1)),
            ),
            const Text('日'),
          ],
        ),
      ),
    );
  }

  static int _daysInMonth(int year, int month) =>
      DateTime(year, month + 1, 0).day;
}

class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.label,
    required this.submitting,
    required this.success,
    required this.progress,
    required this.onPressed,
  });

  final String label;
  final bool submitting;
  final bool success;
  final Animation<double> progress;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    label: success ? '已保存' : '保存',
    button: true,
    liveRegion: success,
    child: RepaintBoundary(
      child: LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) =>
            AnimatedBuilder(
              animation: progress,
              builder: (BuildContext context, Widget? child) {
                final double raw =
                    MediaQuery.disableAnimationsOf(context) && success
                    ? 1
                    : progress.value;
                final double t = AppCurves.emphasized.transform(
                  (raw / 0.65).clamp(0, 1),
                );
                final double check = AppCurves.smooth.transform(
                  ((raw - 0.65) / 0.35).clamp(0, 1),
                );
                return Center(
                  child: SizedBox(
                    key: const ValueKey<String>('record-save-shape'),
                    width: constraints.maxWidth * (1 - t) + 56 * t,
                    height: 56,
                    child: FilledButton(
                      onPressed: onPressed,
                      style: FilledButton.styleFrom(
                        padding: EdgeInsets.zero,
                        shape: const StadiumBorder(),
                        disabledBackgroundColor: success
                            ? Theme.of(context).colorScheme.primary
                            : null,
                        disabledForegroundColor: success
                            ? Theme.of(context).colorScheme.onPrimary
                            : null,
                      ),
                      child: Stack(
                        alignment: Alignment.center,
                        children: <Widget>[
                          Opacity(
                            opacity: 1 - t,
                            child: Text(
                              success
                                  ? '已保存'
                                  : submitting
                                  ? '保存中'
                                  : label,
                            ),
                          ),
                          if (success)
                            CustomPaint(
                              size: const Size(26, 26),
                              painter: _SaveCheckPainter(
                                check,
                                Theme.of(context).colorScheme.onPrimary,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
      ),
    ),
  );
}

class _SaveCheckPainter extends CustomPainter {
  const _SaveCheckPainter(this.progress, this.color);

  final double progress;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final Path path = Path()
      ..moveTo(size.width * 0.15, size.height * 0.5)
      ..lineTo(size.width * 0.4, size.height * 0.75)
      ..lineTo(size.width * 0.85, size.height * 0.25);
    final metric = path.computeMetrics().first;
    canvas.drawPath(
      metric.extractPath(0, metric.length * progress),
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..strokeWidth = 3,
    );
  }

  @override
  bool shouldRepaint(_SaveCheckPainter oldDelegate) =>
      oldDelegate.progress != progress || oldDelegate.color != color;
}

class _RecordSheetRoute extends PopupRoute<void> {
  _RecordSheetRoute({
    required this.catId,
    required this.type,
    required this.initialNow,
    required this.sourceRect,
    required this.editingRecord,
    required this.lastNumericValue,
    required this.reducedMotion,
    required this.barrierLabel,
    required this.themes,
    required this.presentation,
    required this.drawerMotion,
  });

  final String catId;
  final RecordType type;
  final DateTime initialNow;
  final Rect? sourceRect;
  final CatRecord? editingRecord;
  final double? lastNumericValue;
  final CapturedThemes themes;
  final TilePresentationController presentation;
  final DrawerMotionController? drawerMotion;
  TilePresentationLease? _presentationLease;
  bool reducedMotion;
  bool saved = false;
  bool _submitting = false;
  bool _disposed = false;
  bool _linearDrag = false;
  double _dragDistance = 0;

  bool get linearDrag => _linearDrag;

  double computeProgress(Animation<double> animation, {required bool disableAnimations}) {
    final double raw = animation.value.clamp(0.0, 1.0);
    if (disableAnimations) {
      return animation.status == AnimationStatus.dismissed ? 0 : 1;
    }
    if (_linearDrag) return raw;
    if (animation.status == AnimationStatus.reverse) {
      return 1 - AppCurves.sheet.transform(1 - raw);
    }
    return AppCurves.sheet.transform(raw);
  }

  void setSubmitting(bool value) {
    if (_disposed || !isActive || _submitting == value) return;
    _submitting = value;
    changedInternalState();
  }

  @override
  Duration get transitionDuration =>
      reducedMotion ? Duration.zero : AppDurations.sheetEnter;

  @override
  Duration get reverseTransitionDuration => reducedMotion
      ? Duration.zero
      : saved
      ? _saveReturnDuration
      : AppDurations.sheetDismiss;

  void holdPresentation() {
    _presentationLease ??= presentation.acquire((catId: catId, type: type));
  }

  Future<bool> releasePresentation({required bool animate}) {
    final lease = _presentationLease;
    _presentationLease = null;
    return lease?.release(committed: saved, animate: animate) ??
        Future.value(true);
  }

  void cancelPresentation() {
    final lease = _presentationLease;
    _presentationLease = null;
    lease?.release();
  }

  @override
  void dispose() {
    _disposed = true;
    final DrawerMotionController? motion = drawerMotion;
    if (motion != null) {
      scheduleMicrotask(() => motion.release(this));
    }
    if (!saved) scheduleMicrotask(cancelPresentation);
    super.dispose();
  }

  @override
  bool get barrierDismissible => !_submitting && !saved;

  @override
  final String barrierLabel;

  @override
  Color get barrierColor => const Color(0x3D4A4238);

  void syncMotionMode() {
    controller?.duration = transitionDuration;
    controller?.reverseDuration = reverseTransitionDuration;
    if (!reducedMotion || controller?.isAnimating != true) return;
    controller!.value = controller!.status == AnimationStatus.reverse ? 0 : 1;
  }

  void finishSuccess({required bool reducedMotion}) {
    saved = true;
    this.reducedMotion = reducedMotion;
    controller?.reverseDuration = reverseTransitionDuration;
  }

  void startDrag(DragStartDetails details) {
    _dragDistance = 0;
    _linearDrag = true;
  }

  void updateDrag(DragUpdateDetails details) {
    if (!isCurrent || _submitting || saved) return;
    _dragDistance += details.delta.dy;
    if (reducedMotion) return;
    final double height = navigator?.overlay?.context.size?.height ?? 0;
    final double denominator = math.min(760.0, height);
    if (denominator <= 0) return;
    controller!.value = (controller!.value - details.delta.dy / denominator)
        .clamp(0, 1);
  }

  void endDrag(DragEndDetails details) {
    if (!isCurrent || _submitting || saved) return;
    if ((details.primaryVelocity ?? 0) > 700 ||
        _dragDistance > 80 ||
        (_dragDistance > 0 && !reducedMotion && controller!.value < 0.75)) {
      navigator!.pop();
    } else {
      cancelDrag();
    }
  }

  void cancelDrag() {
    if (!isCurrent) return;
    if (reducedMotion) {
      _linearDrag = false;
      controller?.value = 1;
      return;
    }
    controller!
        .animateTo(1, duration: AppDurations.normal, curve: AppCurves.sheet)
        .whenComplete(() {
          if (!_disposed && controller?.value == 1) {
            _linearDrag = false;
          }
        });
  }

  @override
  Widget buildPage(
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
  ) => themes.wrap(
    _RecordRouteMotion(
      route: this,
      child: RecordSheet._hosted(
        catId: catId,
        type: type,
        initialNow: initialNow,
        editingRecord: editingRecord,
        lastNumericValue: lastNumericValue,
        route: this,
      ),
    ),
  );
}

class _RecordRouteMotion extends StatefulWidget {
  const _RecordRouteMotion({required this.route, required this.child});

  final _RecordSheetRoute route;
  final Widget child;

  @override
  State<_RecordRouteMotion> createState() => _RecordRouteMotionState();
}

class _RecordRouteMotionState extends State<_RecordRouteMotion> {
  Animation<double>? _observedAnimation;
  bool _disableAnimations = false;

  @override
  void initState() {
    super.initState();
    _attachAnimation();
  }

  void _attachAnimation() {
    final Animation<double>? next = widget.route.animation;
    if (identical(_observedAnimation, next)) return;
    _observedAnimation?.removeListener(_syncHomeFocus);
    _observedAnimation = next;
    _observedAnimation?.addListener(_syncHomeFocus);
  }

  void _syncHomeFocus() {
    final DrawerMotionController? motion = widget.route.drawerMotion;
    final Animation<double>? anim = _observedAnimation;
    if (motion == null || anim == null) return;
    motion.updateModal(
      widget.route,
      widget.route.computeProgress(
        anim,
        disableAnimations: _disableAnimations,
      ),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _attachAnimation();
    final bool reduced = MediaQuery.disableAnimationsOf(context);
    _disableAnimations = reduced;
    widget.route.reducedMotion = reduced;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      widget.route.syncMotionMode();
      _syncHomeFocus();
    });
  }

  @override
  void dispose() {
    _observedAnimation?.removeListener(_syncHomeFocus);
    final DrawerMotionController? motion = widget.route.drawerMotion;
    final _RecordSheetRoute route = widget.route;
    if (motion != null) {
      scheduleMicrotask(() => motion.release(route));
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final MediaQueryData media = MediaQuery.of(context);
    final Animation<double> animation = widget.route.animation!;
    return AnimatedBuilder(
      animation: animation,
      child: widget.child,
      builder: (BuildContext context, Widget? child) {
        final double progress = widget.route.computeProgress(
          animation,
          disableAnimations: media.disableAnimations,
        );
        final DrawerMotionController? motion = widget.route.drawerMotion;
        // 首页直接点磁贴时，DrawerHomeTransform 已同步负责整页微缩+高斯模糊；
        // 从非首页或已展开的分类抽屉上方打开时，由弹窗自身的 BackdropFilter 提供模糊聚焦。
        final bool applyLocalBlur =
            progress > 0 && (motion == null || motion.drawerProgress > 0);
        final Widget sheet = RecordSheetMorph(
          progress: progress,
          color: Theme.of(context).colorScheme.surface,
          safeInsets: media.padding.copyWith(
            bottom: media.viewInsets.bottom,
          ),
          sourceRect: widget.route.sourceRect,
          child: child!,
        );
        // 保持固定 2 槽位的 Stack 结构，避免 progress 从 0 变正时切换子树类型导致
        // RecordSheetMorph / RecordSheet 的 RenderObject 与 State 被销毁重建。
        return Stack(
          fit: StackFit.expand,
          children: <Widget>[
            applyLocalBlur
                ? Positioned.fill(
                    child: IgnorePointer(
                      child: BackdropFilter(
                        key: const ValueKey<String>(
                          'record-sheet-backdrop-blur',
                        ),
                        filter: ui.ImageFilter.blur(
                          sigmaX: 4 * progress,
                          sigmaY: 4 * progress,
                        ),
                        child: const SizedBox.expand(),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
            sheet,
          ],
        );
      },
    );
  }
}
