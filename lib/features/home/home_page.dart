import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/theme/motion.dart';
import '../../core/utils/date_x.dart';
import '../../core/widgets/ambient_backdrop.dart';
import '../../core/widgets/cat_refresh_indicator.dart';
import '../../core/widgets/paw_toast.dart';
import '../../core/widgets/sleeping_cat_illustration.dart';
import '../../data/cloud/cloud_models.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/db/database.dart';
import '../../data/db/web_database_options.dart';
import '../../data/models/record_type.dart';
import '../../data/models/reminder_schedule.dart';
import '../../data/models/tile_state.dart';
import '../../data/providers.dart';
import '../drawer/category_drawer.dart';
import '../record/record_sheet.dart';
import '../reminders/reminder_providers.dart';
import '../reminders/reminder_summary.dart';
import 'drawer_motion.dart';
import 'tile_edit_mode.dart';
import 'widgets/cat_switcher.dart';
import 'widgets/edit_mode_bar.dart';
import 'widgets/tile_grid.dart';
import 'widgets/tile_display_batch.dart';

class HomePage extends ConsumerWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final Cat? cat = ref.watch(selectedCatProvider);
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color accent = cat == null
        ? catThemeColor(0, isDark: isDark)
        : catThemeColor(cat.themeColorIndex, isDark: isDark);

    // 切猫时整页色调过渡：把 accent 喂给 ColorTween，主题随之重建，
    // 背景、磁贴描边、进度环会一起平滑变色，而不是「啪」地跳过去。
    return TweenAnimationBuilder<Color?>(
      tween: ColorTween(end: accent),
      duration: MediaQuery.disableAnimationsOf(context)
          ? Duration.zero
          : AppDurations.catSwitch,
      curve: AppCurves.emphasized,
      builder: (BuildContext context, Color? animated, Widget? child) {
        return Theme(
          data: buildAppTheme(
            brightness: Theme.of(context).brightness,
            accent: animated ?? accent,
          ),
          child: _HomeScaffold(cat: cat, accent: animated ?? accent),
        );
      },
    );
  }
}

class _HomeScaffold extends ConsumerWidget {
  const _HomeScaffold({required this.cat, required this.accent});

  final Cat? cat;
  final Color accent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final bool editing = ref.watch(tileEditModeProvider);
    final Widget? stateBody = ref
        .watch(catsProvider)
        .when<Widget?>(
          skipLoadingOnRefresh: true,
          loading: () => const _Loading(),
          error: (Object error, StackTrace stack) => _ReadError(
            message: error is WebPersistenceUnavailable
                ? error.message
                : '猫咪加载失败',
            onRetry: () {
              if (error is WebPersistenceUnavailable) {
                ref.invalidate(databaseProvider);
              }
              ref.invalidate(catsProvider);
            },
          ),
          data: (List<Cat> cats) =>
              cat == null ? _Empty(palette: palette) : null,
        );

    return PopScope<Object?>(
      canPop: !editing,
      onPopInvokedWithResult: (bool didPop, Object? _) {
        if (!didPop) ref.read(tileEditModeProvider.notifier).exit();
      },
      child: Scaffold(
        backgroundColor: Color.lerp(
          palette.background,
          accent,
          Theme.of(context).brightness == Brightness.dark ? 0.10 : 0.07,
        ),
        body: SafeArea(
          child: Stack(
            fit: StackFit.expand,
            children: [
              AmbientBackdrop(color: accent),
              stateBody == null
                  ? GestureDetector(
                      // 编辑态时接住落到空白处的点击，这是三条退出路径之一。
                      //
                      // 它是祖先而不是铺在 Stack 最底下的一层：CustomScrollView
                      // 里的 Scrollable 默认 HitTestBehavior.opaque 且铺满整页，
                      // 命中测试到不了它下面的兄弟节点——底层退出层实测一次点击
                      // 都收不到。把 Scrollable 改成 deferToChild 能让点击穿下去，
                      // 但空白处也就按不动页面了：滚动手势同样要靠 Scrollable
                      // 在命中链上才收得到。
                      //
                      // 当祖先反而正好：祖先的识别器最后进竞技场，任何更深的
                      // 识别器都赢在它前面。磁贴的 CreamCard 永远挂着
                      // onTapDown/onTapUp，点在磁贴上是磁贴赢（不退出）；「完成」
                      // 与猫咪头像同理；只有谁都不接的空白处才轮到这里。
                      //
                      // 这一层必须常驻、只切 onTap：长按抬起磁贴与进入编辑态是
                      // 同一帧，此时若在网格之上插入一层 widget，下面整棵子树会
                      // 重新 inflate、LongPressDraggable 的 State 被 dispose，
                      // 这次拖拽就被静默丢掉了。
                      onTap: editing
                          ? () => ref.read(tileEditModeProvider.notifier).exit()
                          : null,
                      child: Stack(
                        fit: StackFit.expand,
                        children: <Widget>[
                          DrawerHomeTransform(
                            child: _content(context, ref, editing),
                          ),
                          CategoryDrawer(
                            catId: cat!.id,
                            onOpenRecord: (RecordType type) {
                              final TileState? currentState = ref.read(
                                tileStateProvider((catId: cat!.id, type: type)),
                              );
                              showRecordSheet(
                                context,
                                catId: cat!.id,
                                type: type,
                                lastNumericValue: currentState is TileValue
                                    ? currentState.value
                                    : null,
                              );
                            },
                            onOpenHistory: (RecordType type) {
                              context.push(
                                '/cats/${Uri.encodeComponent(cat!.id)}/records/${type.storageKey}',
                              );
                            },
                          ),
                          Align(
                            alignment: Alignment.topCenter,
                            // 不再包 SafeArea：body 已经是 SafeArea，编辑条作为这个
                            // Stack 的子节点本就在安全区内，再包一层是双倍顶部内距。
                            child: EditModeBar(
                              visible: editing,
                              onDone: () => ref
                                  .read(tileEditModeProvider.notifier)
                                  .exit(),
                            ),
                          ),
                        ],
                      ),
                    )
                  : Stack(
                      fit: StackFit.expand,
                      children: [
                        stateBody,
                        const Positioned(
                          top: 16,
                          right: 20,
                          child: _SettingsButton(),
                        ),
                      ],
                    ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _refresh(BuildContext context, WidgetRef ref) async {
    final catId = cat!.id;
    // Keep autoDispose/stream providers actively subscribed during refresh so
    // Riverpod 3 never disposes or pauses in-flight streams while tiles reload.
    final subscriptions = <ProviderSubscription<Object?>>[
      ref.listenManual(tileWeightTrendRecordsProvider(catId), (_, _) {}),
    ];
    try {
      if (ref.read(authUserProvider).value != null) {
        await ref.read(syncEngineProvider).syncNow();
      }
      ref.invalidate(localDayProvider);
      ref.invalidate(tileRecordsProvider);
      ref.invalidate(tileRuleProvider);
      ref.invalidate(reminderScheduleProvider);
      ref.invalidate(reminderClockProvider);
      await Future.wait<void>([
        ref.refresh(catsProvider.future).then<void>((_) {}),
        ref
            .refresh(tileWeightTrendRecordsProvider(catId).future)
            .then<void>((_) {}),
        ref.refresh(tilesProvider(catId).future).then<void>((tiles) async {
          if (!context.mounted) return;
          final futures = <Future<Object?>>[];
          for (final tile in tiles) {
            final type = RecordType.fromStorageKey(tile.recordType);
            if (type == null) continue;
            final key = (catId: catId, type: type);
            subscriptions.add(
              ref.listenManual(tileRecordsProvider(key), (_, _) {}),
            );
            subscriptions.add(
              ref.listenManual(tileRuleProvider(key), (_, _) {}),
            );
            futures.add(ref.read(tileRecordsProvider(key).future));
            futures.add(ref.read(tileRuleProvider(key).future));
          }
          await Future.wait<Object?>(futures);
        }),
      ]);
    } catch (_) {
      if (context.mounted) {
        showPawToast(context, '刷新失败，请稍后重试');
      }
    } finally {
      for (final sub in subscriptions) {
        sub.close();
      }
    }
  }

  Widget _content(BuildContext context, WidgetRef ref, bool editing) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);

    return CatRefreshIndicator(
      enabled: !editing,
      onRefresh: () => _refresh(context, ref),
      child: CustomScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        slivers: <Widget>[
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _Greeting(cat: cat!, palette: palette),
                  ),
                  const SizedBox(width: 4),
                  _RemindersButton(catId: cat!.id),
                  const _SettingsButton(),
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: CatSwitcher(
              onOpenProfile: (Cat cat) =>
                  context.push('/cats/${Uri.encodeComponent(cat.id)}'),
              onAddCat: () => context.push('/cats/new'),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: ReminderSummary(catId: cat!.id),
            ),
          ),
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
            sliver: SliverToBoxAdapter(
              child: TileGrid(
                catId: cat!.id,
                accent: accent,
                onOpenHistory: ({required String catId, required RecordType type}) {
                  context.push(
                    '/cats/${Uri.encodeComponent(catId)}/records/${type.storageKey}',
                  );
                },
                onOpenRecord:
                    ({
                      required String catId,
                      required RecordType type,
                      required Rect sourceRect,
                    }) {
                      final TileState? currentState = ref.read(
                        tileStateProvider((catId: catId, type: type)),
                      );
                      showRecordSheet(
                        context,
                        catId: catId,
                        type: type,
                        sourceRect: sourceRect,
                        lastNumericValue: currentState is TileValue
                            ? currentState.value
                            : null,
                      );
                    },
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _RemindersButton extends ConsumerWidget {
  const _RemindersButton({required this.catId});

  final String catId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final CreamPalette palette = CreamPalette.of(Theme.of(context).brightness);
    final DateTime now = ref.watch(reminderClockProvider);
    final List<ReminderScheduleEntry> entries =
        ref.watch(reminderScheduleProvider).value ??
        const <ReminderScheduleEntry>[];
    final Iterable<ReminderScheduleEntry> local = entries.where(
      (ReminderScheduleEntry entry) =>
          entry.catId == catId && entry.isValid && entry.isActionable(now),
    );
    final bool hasActionable = local.isNotEmpty;
    final bool hasOverdue = local.any(
      (ReminderScheduleEntry entry) => (entry.daysRemaining(now) ?? 0) < 0,
    );
    return IconButton(
      key: const ValueKey('home-reminders'),
      tooltip: hasOverdue
          ? '提醒（有逾期事项）'
          : hasActionable
          ? '提醒（有待办事项）'
          : '提醒',
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      onPressed: () {
        ref.read(tileEditModeProvider.notifier).exit();
        context.push('/reminders?catId=${Uri.encodeComponent(catId)}');
      },
      icon: Stack(
        clipBehavior: Clip.none,
        children: <Widget>[
          const Icon(Icons.notifications_none),
          if (hasActionable)
            Positioned(
              top: -2,
              right: -2,
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: hasOverdue
                      ? palette.overdue
                      : Theme.of(context).colorScheme.primary,
                  shape: BoxShape.circle,
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _SettingsButton extends ConsumerWidget {
  const _SettingsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final int inviteCount =
        ref.watch(syncUiStateProvider).value?.incomingInvitesCount ?? 0;
    return IconButton(
      key: const ValueKey('home-settings'),
      tooltip: '设置',
      constraints: const BoxConstraints(minWidth: 48, minHeight: 48),
      onPressed: () {
        ref.read(tileEditModeProvider.notifier).exit();
        context.push('/settings');
      },
      icon: Badge(
        isLabelVisible: inviteCount > 0,
        label: Text('$inviteCount'),
        child: const Icon(Icons.settings_outlined),
      ),
    );
  }
}

class _Greeting extends ConsumerWidget {
  const _Greeting({required this.cat, required this.palette});

  final Cat cat;
  final CreamPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final DateTime today = ref.watch(localDayProvider);
    final String? ageLabel = cat.birthday == null
        ? null
        : formatCatAge(
            DateTime.fromMillisecondsSinceEpoch(cat.birthday!),
            today,
          );
    final String? togetherLabel = cat.adoptedAt == null
        ? null
        : formatCompanionshipDays(
            DateTime.fromMillisecondsSinceEpoch(cat.adoptedAt!),
            today,
          );
    final List<String> meta = <String>[
      ?ageLabel,
      ?togetherLabel,
    ];
    final Widget greeting = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          cat.name,
          style: TextStyle(
            fontSize: 28,
            fontWeight: FontWeight.w700,
            color: palette.textPrimary,
          ),
        ),
        if (meta.isNotEmpty)
          Text(
            meta.join(' · '),
            style: TextStyle(fontSize: 13, color: palette.textSecondary),
          ),
      ],
    );
    if (MediaQuery.disableAnimationsOf(context)) return greeting;
    return greeting
        .animate()
        .fadeIn(duration: AppDurations.normal)
        .moveY(begin: -8, end: 0, curve: AppCurves.smooth);
  }
}

class _Empty extends ConsumerWidget {
  const _Empty({required this.palette});

  final CreamPalette palette;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AuthUserSummary? user = ref.watch(authUserProvider).value;
    final int inviteCount =
        ref.watch(syncUiStateProvider).value?.incomingInvitesCount ?? 0;
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          const SleepingCatIllustration(),
          const SizedBox(height: 16),
          Text(
            '还没有猫咪',
            style: TextStyle(fontSize: 15, color: palette.textSecondary),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            onPressed: () => context.push('/cats/new'),
            icon: const Icon(Icons.add),
            label: const Text('创建第一只猫'),
            style: FilledButton.styleFrom(minimumSize: const Size(44, 44)),
          ),
          if (user != null) ...<Widget>[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () => context.push('/account'),
              icon: const Icon(Icons.group_add_outlined, size: 18),
              label: Text(
                inviteCount > 0 ? '查看共同管理邀请 ($inviteCount)' : '输入邀请码加入小猫',
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Loading extends StatelessWidget {
  const _Loading();

  @override
  Widget build(BuildContext context) => const Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        CircularProgressIndicator(),
        SizedBox(height: 16),
        Text('正在加载猫咪'),
      ],
    ),
  );
}

class _ReadError extends StatelessWidget {
  const _ReadError({required this.onRetry, required this.message});

  final VoidCallback onRetry;
  final String message;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: Text(message, textAlign: TextAlign.center),
        ),
        const SizedBox(height: 16),
        FilledButton(onPressed: onRetry, child: const Text('重试')),
      ],
    ),
  );
}
