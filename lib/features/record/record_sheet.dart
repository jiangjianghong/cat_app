import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/widgets/wheel_picker.dart';
import '../../core/widgets/paw_particles.dart';
import '../../data/models/record_draft.dart';
import '../../data/models/record_type.dart';
import '../../data/photo/photo_store.dart';
import '../../data/providers.dart';
import '../../data/services/record_form_controller.dart';
import 'forms/chips_form.dart';
import 'forms/composite_form.dart';
import 'forms/narrative_form.dart';
import 'forms/numeric_form.dart';
import 'forms/segmented_form.dart';
import 'forms/time_only_form.dart';

Future<void> showRecordSheet(
  BuildContext context, {
  required String catId,
  required RecordType type,
  Rect? sourceRect,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (BuildContext context) => RecordSheet(
      catId: catId,
      type: type,
      initialNow: DateTime.now(),
      sourceRect: sourceRect,
    ),
  );
}

class RecordSheet extends ConsumerStatefulWidget {
  const RecordSheet({
    required this.catId,
    required this.type,
    required this.initialNow,
    this.sourceRect,
    super.key,
  });

  final String catId;
  final RecordType type;
  final DateTime initialNow;
  final Rect? sourceRect;

  @override
  ConsumerState<RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends ConsumerState<RecordSheet> {
  bool _customDate = false;
  bool _showNote = false;
  bool _showPhotos = false;
  bool _saved = false;
  bool _entered = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) setState(() => _entered = true);
    });
  }

  RecordFormArgs get _args => RecordFormArgs(
    catId: widget.catId,
    type: widget.type,
    initialNow: widget.initialNow,
  );

  RecordFormController get _controller =>
      ref.read(recordFormProvider(_args).notifier);

  @override
  Widget build(BuildContext context) {
    final RecordDraft draft = ref.watch(recordFormProvider(_args));
    final bool expandedTime = widget.type.requiresExpandedTime;
    final Size viewport = MediaQuery.sizeOf(context);
    final Alignment sourceAlignment = widget.sourceRect == null
        ? Alignment.bottomCenter
        : Alignment(
            (widget.sourceRect!.center.dx / viewport.width) * 2 - 1,
            (widget.sourceRect!.center.dy / viewport.height) * 2 - 1,
          );
    return SafeArea(
      child: AnimatedScale(
        scale: widget.sourceRect == null || _entered ? 1 : 0.92,
        alignment: sourceAlignment,
        duration: const Duration(milliseconds: 400),
        curve: Curves.easeOutCubic,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 240),
          constraints: const BoxConstraints(maxHeight: 760),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(32)),
          ),
          child: SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              20 + MediaQuery.viewInsetsOf(context).bottom,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Center(
                  child: Container(
                    width: 42,
                    height: 4,
                    decoration: BoxDecoration(
                      color: Theme.of(context).dividerColor,
                      borderRadius: BorderRadius.circular(4),
                    ),
                  ),
                ),
                const SizedBox(height: 18),
                Row(
                  children: <Widget>[
                    Icon(
                      widget.type.icon,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      widget.type.label,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ],
                ),
                const SizedBox(height: 20),
                _buildBody(draft),
                const SizedBox(height: 18),
                _DateSection(
                  value: draft.occurredAt,
                  initialNow: widget.initialNow,
                  custom: _customDate,
                  expandedTime: expandedTime,
                  onChanged: _controller.setOccurredAt,
                  onCustomChanged: () =>
                      setState(() => _customDate = !_customDate),
                ),
                const SizedBox(height: 12),
                _buildNote(draft),
                const SizedBox(height: 8),
                _buildPhotos(draft),
                const SizedBox(height: 18),
                _SaveButton(
                  submitting: draft.isSubmitting,
                  success: _saved,
                  onPressed: draft.isSubmitting ? null : () => _save(draft),
                ),
                if (draft.isSubmitting) const SizedBox(height: 8),
                if (draft.isSubmitting) const Center(child: Text('正在保存…')),
                if (_saved) const SizedBox(height: 72, child: PawParticles()),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildBody(RecordDraft draft) {
    void changed(RecordDraft next) {
      ref.read(recordFormProvider(_args).notifier).replaceDraft(next);
    }

    return switch (widget.type.form) {
      RecordFormKind.numeric => NumericForm(draft: draft, onChanged: changed),
      RecordFormKind.chips => StreamBuilder<List<String>>(
        stream: ref
            .watch(recordRepositoryProvider)
            .watchRecentTextValues(widget.catId, widget.type),
        builder: (BuildContext context, AsyncSnapshot<List<String>> snapshot) =>
            ChipsForm(
              draft: draft,
              suggestions: snapshot.data ?? const <String>[],
              onChanged: changed,
            ),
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
      maxLines: 2,
      onChanged: _controller.setNote,
      decoration: const InputDecoration(hintText: '写点备注'),
    );
  }

  Widget _buildPhotos(RecordDraft draft) {
    final bool cameraAvailable =
        !kIsWeb &&
        (defaultTargetPlatform == TargetPlatform.android ||
            defaultTargetPlatform == TargetPlatform.iOS);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        TextButton.icon(
          onPressed: draft.pendingPhotos.length >= 6
              ? null
              : () => setState(() => _showPhotos = !_showPhotos),
          icon: const Icon(Icons.photo_outlined),
          label: Text(
            '添加照片${draft.pendingPhotos.isEmpty ? '' : ' (${draft.pendingPhotos.length}/6)'}',
          ),
        ),
        if (_showPhotos || draft.pendingPhotos.isNotEmpty)
          Wrap(
            spacing: 8,
            children: <Widget>[
              OutlinedButton.icon(
                onPressed: draft.pendingPhotos.length >= 6
                    ? null
                    : _pickGallery,
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('相册'),
              ),
              if (cameraAvailable)
                OutlinedButton.icon(
                  onPressed: draft.pendingPhotos.length >= 6
                      ? null
                      : _pickCamera,
                  icon: const Icon(Icons.camera_alt_outlined),
                  label: const Text('相机'),
                ),
              for (int i = 0; i < draft.pendingPhotos.length; i++)
                InputChip(
                  label: Text(draft.pendingPhotos[i].sourceName),
                  onDeleted: () => _controller.removePendingPhoto(i),
                ),
            ],
          ),
      ],
    );
  }

  Future<void> _pickGallery() async {
    try {
      final RecordDraft draft = ref.read(recordFormProvider(_args));
      final List<PendingPhoto> photos = await ref
          .read(photoStoreProvider)
          .pickGallery(maxCount: 6 - draft.pendingPhotos.length);
      _controller.addPendingPhotos(photos);
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未获得照片权限，可在系统设置中开启')));
      }
    }
  }

  Future<void> _pickCamera() async {
    try {
      final PendingPhoto? photo = await ref
          .read(photoStoreProvider)
          .pickCamera();
      if (photo != null) {
        _controller.addPendingPhotos(<PendingPhoto>[photo]);
      }
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('未获得相机权限，可在系统设置中开启')));
      }
    }
  }

  Future<void> _save(RecordDraft draft) async {
    try {
      await _controller.submit();
      if (!mounted) return;
      setState(() => _saved = true);
      await Future<void>.delayed(const Duration(milliseconds: 420));
      if (mounted) Navigator.of(context).pop();
    } on RecordValidationException catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(error.validation.errors.values.first)),
        );
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(const SnackBar(content: Text('保存失败，请重试')));
      }
    }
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

  @override
  Widget build(BuildContext context) {
    DateTime dateFor(int daysAgo) => DateTime(
      initialNow.year,
      initialNow.month,
      initialNow.day - daysAgo,
      value.hour,
      value.minute,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Wrap(
          spacing: 8,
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
          ],
        ),
        if (custom)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: _DateWheels(
              value: value,
              initialNow: initialNow,
              onChanged: onChanged,
            ),
          ),
        if (expandedTime)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              '时间 ${value.hour.toString().padLeft(2, '0')}:${value.minute.toString().padLeft(2, '0')}',
            ),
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
    final int year = value.year.clamp(2000, initialNow.year);
    final int monthLimit = year == initialNow.year ? initialNow.month : 12;
    final int month = value.month.clamp(1, monthLimit);
    final int dayLimit = _daysInMonth(year, month).clamp(
      1,
      year == initialNow.year && month == initialNow.month
          ? initialNow.day
          : 31,
    );
    final int day = value.day.clamp(1, dayLimit);
    DateTime setDate({int? nextYear, int? nextMonth, int? nextDay}) {
      final int y = (nextYear ?? year).clamp(2000, initialNow.year);
      final int mLimit = y == initialNow.year ? initialNow.month : 12;
      final int m = (nextMonth ?? month).clamp(1, mLimit);
      final int dLimit = _daysInMonth(y, m).clamp(
        1,
        y == initialNow.year && m == initialNow.month ? initialNow.day : 31,
      );
      final int d = (nextDay ?? day).clamp(1, dLimit);
      return DateTime(y, m, d, value.hour, value.minute);
    }

    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: <Widget>[
        WheelPicker(
          values: <String>[for (int y = 2000; y <= initialNow.year; y++) '$y'],
          value: year - 2000,
          label: '年份',
          onChanged: (int index) => onChanged(setDate(nextYear: 2000 + index)),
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
    );
  }

  static int _daysInMonth(int year, int month) =>
      DateTime(year, month + 1, 0).day;
}

class _SaveButton extends StatelessWidget {
  const _SaveButton({
    required this.submitting,
    required this.success,
    required this.onPressed,
  });

  final bool submitting;
  final bool success;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: '保存',
      button: true,
      child: SizedBox(
        width: double.infinity,
        child: FilledButton.icon(
          onPressed: onPressed,
          icon: Icon(
            success
                ? Icons.check
                : submitting
                ? Icons.hourglass_top
                : Icons.check,
          ),
          label: Text(
            success
                ? '已保存'
                : submitting
                ? '保存中'
                : '保存',
          ),
        ),
      ),
    );
  }
}
