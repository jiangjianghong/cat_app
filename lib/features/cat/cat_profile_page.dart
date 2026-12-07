import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_theme.dart';
import '../../core/theme/colors.dart';
import '../../core/utils/date_x.dart';
import '../../core/widgets/paw_toast.dart';
import '../../data/cloud/cloud_providers.dart';
import '../../data/db/database.dart';
import '../../data/db/web_database_options.dart';
import '../../data/models/enums.dart';
import '../../data/models/history_range.dart';
import '../../data/models/record_presentation.dart';
import '../../data/models/record_type.dart';
import '../../data/providers.dart';
import '../detail/record_detail_sheet.dart';
import '../record/record_sheet.dart';
import '../settings/app_settings.dart';
import 'cat_profile_providers.dart';
import 'widgets/page_status.dart';
import 'widgets/record_timeline.dart';
import 'widgets/stored_photo.dart';
import 'widgets/weight_chart.dart';

class CatProfilePage extends ConsumerStatefulWidget {
  const CatProfilePage({required this.catId, super.key});
  final String catId;
  @override
  ConsumerState<CatProfilePage> createState() => _CatProfilePageState();
}

class _CatProfilePageState extends ConsumerState<CatProfilePage> {
  late HistoryRange _range =
      ref.read(appSettingsProvider).value?.defaultHistoryRange ??
      HistoryRange.days90;
  RecordCategory? _selectedCategory;
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  bool _queued = false;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _loadMore({bool explicit = false}) {
    final window = ref.read(catTimelineProvider(widget.catId));
    if (window.isLoading || window.hasError || window.value?.hasMore != true) {
      return;
    }
    ref
        .read(catTimelineLimitProvider(widget.catId).notifier)
        .loadMore(explicit: explicit);
  }

  bool _onScroll(ScrollNotification event) {
    if (event.depth != 0 || event.metrics.extentAfter > 300 || _queued) {
      return false;
    }
    _queued = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _queued = false;
      if (mounted) _loadMore();
    });
    return false;
  }

  bool get _hasActiveFilter =>
      _selectedCategory != null || _searchQuery.trim().isNotEmpty;

  bool _matchesFilter(RecordPresentation record) {
    if (_selectedCategory != null &&
        record.type.category != _selectedCategory) {
      return false;
    }
    final String query = _searchQuery.trim().toLowerCase();
    if (query.isEmpty) return true;
    if (record.type.label.toLowerCase().contains(query)) return true;
    if (record.primarySummary.toLowerCase().contains(query)) return true;
    if (record.note != null && record.note!.toLowerCase().contains(query)) {
      return true;
    }
    for (final MapEntry<String, String> entry in record.details.entries) {
      if (entry.key.toLowerCase().contains(query) ||
          entry.value.toLowerCase().contains(query)) {
        return true;
      }
    }
    return false;
  }

  void _clearFilters() {
    _searchController.clear();
    setState(() {
      _selectedCategory = null;
      _searchQuery = '';
    });
  }

  @override
  Widget build(BuildContext context) {
    final cat = ref.watch(catProvider(widget.catId));
    final brightness = Theme.of(context).brightness;
    final accent = catThemeColor(
      cat.value?.themeColorIndex ?? 0,
      isDark: brightness == Brightness.dark,
    );
    return Theme(
      data: buildAppTheme(brightness: brightness, accent: accent),
      child: Builder(
        builder: (BuildContext themedContext) => Scaffold(
          appBar: AppBar(
            title: const Text('猫咪档案'),
            leading: IconButton(
              tooltip: '返回首页',
              onPressed: () {
                if (themedContext.canPop()) {
                  themedContext.pop();
                } else {
                  themedContext.go('/');
                }
              },
              icon: const Icon(Icons.arrow_back),
            ),
            actions: [
              if (cat.value != null) ...[
                IconButton(
                  key: const ValueKey('profile-sharing'),
                  tooltip: '共同管理',
                  icon: const Icon(Icons.group_add_outlined),
                  onPressed: () => themedContext.push(
                    '/cats/${Uri.encodeComponent(widget.catId)}/sharing',
                  ),
                ),
                IconButton(
                  key: const ValueKey('profile-reminders'),
                  tooltip: '管理提醒',
                  icon: const Icon(Icons.notifications_none),
                  onPressed: () => themedContext.push(
                    '/reminders?catId=${Uri.encodeComponent(widget.catId)}',
                  ),
                ),
                IconButton(
                  tooltip: '编辑猫咪',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => themedContext.push(
                    '/cats/${Uri.encodeComponent(widget.catId)}/edit',
                  ),
                ),
              ],
            ],
          ),
          body: cat.when(
            loading: () => const SectionLoading(),
            error: (error, _) => PageStatus(
              message: error is WebPersistenceUnavailable
                  ? error.message
                  : '暂时无法读取猫咪档案',
              onRetry: () {
                if (error is WebPersistenceUnavailable) {
                  ref.invalidate(databaseProvider);
                }
                ref.invalidate(catProvider(widget.catId));
              },
            ),
            data: (cat) => cat == null
                ? const PageStatus(message: '找不到这只猫咪')
                : _profile(themedContext, cat, accent),
          ),
        ),
      ),
    );
  }

  Widget _profile(BuildContext context, Cat cat, Color accent) {
    final weightKey = (catId: cat.id, range: _range);
    final weights = ref.watch(weightHistoryProvider(weightKey));
    final timeline = ref.watch(catTimelineProvider(cat.id));
    final now = ref.watch(historyNowProvider);
    final bool signedIn = ref.watch(authUserProvider).value != null;
    final CatCloudMetaData? cloudMeta = signedIn
        ? ref.watch(catCloudMetaProvider(cat.id)).value
        : null;
    final List<CatMembersCacheData> cachedMembers = signedIn
        ? (ref.watch(catMembersCacheProvider(cat.id)).value ??
              const <CatMembersCacheData>[])
        : const <CatMembersCacheData>[];
    final String? together = cat.adoptedAt == null
        ? null
        : formatCompanionshipDays(
            DateTime.fromMillisecondsSinceEpoch(cat.adoptedAt!),
            now,
          );
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 760),
        child: NotificationListener<ScrollNotification>(
          onNotification: _onScroll,
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(24),
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: .16),
                          borderRadius: BorderRadius.circular(28),
                        ),
                        child: Column(
                          children: [
                            ClipOval(
                              child: SizedBox.square(
                                dimension: 96,
                                child: cat.avatarPath == null
                                    ? ColoredBox(
                                        color: accent.withValues(alpha: .25),
                                        child: Center(
                                          child: Text(
                                            cat.name.characters.firstOrNull ??
                                                '猫',
                                            style: Theme.of(
                                              context,
                                            ).textTheme.displaySmall,
                                          ),
                                        ),
                                      )
                                    : StoredPhoto(
                                        path: cat.avatarPath!,
                                        fallback: Text(
                                          cat.name.characters.firstOrNull ??
                                              '猫',
                                        ),
                                      ),
                              ),
                            ),
                            const SizedBox(height: 16),
                            Text(
                              cat.name,
                              textAlign: TextAlign.center,
                              style: Theme.of(context).textTheme.headlineMedium
                                  ?.copyWith(fontWeight: FontWeight.w600),
                            ),
                            if (cat.breed != null || cat.birthday != null)
                              Padding(
                                padding: const EdgeInsets.only(top: 8),
                                child: Text(
                                  [
                                    if (cat.birthday != null)
                                      formatCatAge(
                                        DateTime.fromMillisecondsSinceEpoch(
                                          cat.birthday!,
                                        ),
                                        now,
                                      ),
                                    if (cat.breed != null) cat.breed!,
                                  ].join(' · '),
                                  textAlign: TextAlign.center,
                                ),
                              ),
                            const SizedBox(height: 18),
                            Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              alignment: WrapAlignment.center,
                              children: [
                                if (cat.gender != Gender.unknown)
                                  Chip(
                                    label: Text(switch (cat.gender) {
                                      Gender.male => '男孩子',
                                      Gender.female => '女孩子',
                                      Gender.unknown => '性别未填写',
                                    }),
                                  ),
                                Chip(
                                  label: Text(cat.isNeutered ? '已绝育' : '未绝育'),
                                ),
                                if (together != null)
                                  Chip(label: Text(together)),
                                if (cloudMeta?.shareCode != null &&
                                    cloudMeta!.shareCode!.isNotEmpty)
                                  ActionChip(
                                    key: const ValueKey('profile-share-code'),
                                    avatar: const Icon(
                                      Icons.copy_rounded,
                                      size: 15,
                                    ),
                                    label: Text('ID: ${cloudMeta.shareCode!}'),
                                    onPressed: () async {
                                      await Clipboard.setData(
                                        ClipboardData(
                                          text: cloudMeta.shareCode!,
                                        ),
                                      );
                                      if (context.mounted) {
                                        showPawToast(
                                          context,
                                          '已复制猫咪 ID：${cloudMeta.shareCode!}',
                                        );
                                      }
                                    },
                                  ),
                                if (cachedMembers.length > 1)
                                  ActionChip(
                                    avatar: const Icon(
                                      Icons.group_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      '${cachedMembers.length} 人共同管理',
                                    ),
                                    onPressed: () => context.push(
                                      '/cats/${Uri.encodeComponent(cat.id)}/sharing',
                                    ),
                                  ),
                              ],
                            ),
                            if (cat.birthday != null)
                              _dateRow('生日', cat.birthday!),
                            if (cat.adoptedAt != null)
                              _dateRow('来到家里', cat.adoptedAt!),
                          ],
                        ),
                      ),
                      const SizedBox(height: 24),
                      Container(
                        padding: const EdgeInsets.all(20),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          borderRadius: BorderRadius.circular(24),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              alignment: WrapAlignment.spaceBetween,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 12,
                              runSpacing: 4,
                              children: [
                                Text(
                                  '体重的变化',
                                  style: Theme.of(context).textTheme.titleLarge,
                                ),
                                TextButton.icon(
                                  key: const ValueKey('profile-weight-detail'),
                                  onPressed: () => context.push(
                                    '/cats/${Uri.encodeComponent(cat.id)}/records/${RecordType.weight.storageKey}',
                                  ),
                                  icon: const Icon(Icons.open_in_new, size: 16),
                                  label: const Text('详情'),
                                ),
                              ],
                            ),
                            const SizedBox(height: 14),
                            HistoryRangeSelector(
                              value: _range,
                              onChanged: (value) =>
                                  setState(() => _range = value),
                            ),
                            const SizedBox(height: 20),
                            weights.when(
                              loading: () => const SectionLoading(),
                              error: (_, _) => SectionError(
                                onRetry: () => ref.invalidate(
                                  weightHistoryProvider(weightKey),
                                ),
                              ),
                              data: (stats) => WeightChart(
                                statistics: stats,
                                accent: accent,
                                onAddRecord: () => showRecordSheet(
                                  context,
                                  catId: cat.id,
                                  type: RecordType.weight,
                                  lastNumericValue: stats.latest,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 28),
                      Text(
                        '相伴的每一天',
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        key: const ValueKey('profile-timeline-search'),
                        controller: _searchController,
                        onChanged: (String value) =>
                            setState(() => _searchQuery = value),
                        decoration: InputDecoration(
                          hintText: '搜索记录、药名、粮牌子或备注',
                          prefixIcon: const Icon(Icons.search, size: 20),
                          suffixIcon: _searchQuery.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: '清除搜索',
                                  onPressed: () {
                                    _searchController.clear();
                                    setState(() => _searchQuery = '');
                                  },
                                  icon: const Icon(Icons.close, size: 18),
                                ),
                          isDense: true,
                          filled: true,
                          fillColor: Theme.of(context).colorScheme.surface,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(16),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          ChoiceChip(
                            key: const ValueKey('profile-filter-all'),
                            label: const Text('全部'),
                            selected: _selectedCategory == null,
                            onSelected: (_) =>
                                setState(() => _selectedCategory = null),
                          ),
                          for (final RecordCategory category
                              in RecordCategory.values)
                            ChoiceChip(
                              key: ValueKey('profile-filter-${category.name}'),
                              label: Text(category.label),
                              selected: _selectedCategory == category,
                              onSelected: (_) => setState(
                                () => _selectedCategory =
                                    _selectedCategory == category
                                    ? null
                                    : category,
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                sliver: timeline.when(
                  skipLoadingOnReload: true,
                  loading: () =>
                      const SliverToBoxAdapter(child: SectionLoading()),
                  error: (_, _) => SliverToBoxAdapter(
                    child: SectionError(
                      onRetry: () =>
                          ref.invalidate(catTimelineProvider(cat.id)),
                    ),
                  ),
                  data: (window) {
                    if (!_hasActiveFilter) {
                      return RecordTimeline(
                        window: window,
                        onOpenRecord: (record) =>
                            showRecordDetailSheet(context, record: record),
                        onLoadMore: () => _loadMore(explicit: true),
                      );
                    }
                    final List<RecordPresentation> filtered = window.records
                        .where(_matchesFilter)
                        .toList(growable: false);
                    if (filtered.isEmpty) {
                      return SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 32),
                          child: Center(
                            child: Column(
                              children: [
                                const Text('没有符合条件的记录'),
                                const SizedBox(height: 10),
                                Wrap(
                                  spacing: 8,
                                  children: [
                                    TextButton(
                                      onPressed: _clearFilters,
                                      child: const Text('清除筛选'),
                                    ),
                                    if (window.hasMore)
                                      OutlinedButton(
                                        onPressed: () =>
                                            _loadMore(explicit: true),
                                        child: const Text('加载更早记录'),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      );
                    }
                    return RecordTimeline(
                      window: HistoryWindow(
                        records: filtered,
                        hasMore: window.hasMore,
                        autoLoadEnabled: window.autoLoadEnabled,
                      ),
                      onOpenRecord: (record) =>
                          showRecordDetailSheet(context, record: record),
                      onLoadMore: () => _loadMore(explicit: true),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _dateRow(String label, int milliseconds) => Padding(
    padding: const EdgeInsets.only(top: 10),
    child: Text(
      '$label · ${DateFormat('yyyy 年 M 月 d 日').format(DateTime.fromMillisecondsSinceEpoch(milliseconds))}',
    ),
  );
}

class HistoryRangeSelector extends StatelessWidget {
  const HistoryRangeSelector({
    required this.value,
    required this.onChanged,
    super.key,
  });
  final HistoryRange value;
  final ValueChanged<HistoryRange> onChanged;
  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      for (final range in HistoryRange.values)
        ChoiceChip(
          label: Text(switch (range) {
            HistoryRange.days30 => '30 天',
            HistoryRange.days90 => '90 天',
            HistoryRange.all => '全部',
          }),
          selected: range == value,
          onSelected: (_) => onChanged(range),
        ),
    ],
  );
}
