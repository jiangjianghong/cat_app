import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/theme/motion.dart';
import '../../../core/widgets/cream_card.dart';
import '../../../data/db/database.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/record_type.dart';
import '../../../data/models/tile_state.dart';
import '../../../data/providers.dart';
import 'tile_content.dart';

typedef TileRecordOpener =
    void Function({
      required String catId,
      required RecordType type,
      required Rect sourceRect,
    });

/// 首页磁贴网格。2 列，wide 占满一行、small 占半行。
///
/// 用 [Wrap] 而不是 GridView：GridView 处理不等宽 span 需要
/// SliverGridDelegate 自定义，而 Wrap 只要给对宽度就能自动折行，
/// 后续插入编辑态的拖拽排序也更容易接管布局。
class TileGrid extends ConsumerWidget {
  const TileGrid({
    required this.catId,
    required this.accent,
    this.onOpenRecord,
    super.key,
  });

  final String catId;
  final Color accent;
  final TileRecordOpener? onOpenRecord;

  static const double _gap = 12;
  static const double _height = 112;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final AsyncValue<List<Tile>> tiles = ref.watch(tilesProvider(catId));

    return tiles.when(
      loading: () => const SizedBox(height: _height),
      error: (Object e, StackTrace s) => Text('磁贴加载失败：$e'),
      data: (List<Tile> list) => LayoutBuilder(
        builder: (BuildContext context, BoxConstraints constraints) {
          final double smallWidth = (constraints.maxWidth - _gap) / 2;

          return Wrap(
            spacing: _gap,
            runSpacing: _gap,
            children: <Widget>[
              for (final (int i, Tile tile) in list.indexed)
                SizedBox(
                  width: tile.size == TileSize.wide
                      ? constraints.maxWidth
                      : smallWidth,
                  height: _height,
                  child:
                      _TileCard(
                            tile: tile,
                            accent: accent,
                            onOpenRecord: onOpenRecord,
                          )
                          .animate(delay: AppDurations.stagger * i)
                          .fadeIn(duration: AppDurations.normal)
                          .moveY(
                            begin: 24,
                            end: 0,
                            duration: AppDurations.normal,
                            curve: AppCurves.smooth,
                          )
                          .scaleXY(
                            begin: 0.92,
                            end: 1,
                            duration: AppDurations.normal,
                            curve: AppCurves.smooth,
                          ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _TileCard extends ConsumerWidget {
  const _TileCard({
    required this.tile,
    required this.accent,
    this.onOpenRecord,
  });

  final Tile tile;
  final Color accent;
  final TileRecordOpener? onOpenRecord;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final RecordType? type = RecordType.fromStorageKey(tile.recordType);

    // 数据库里存着本版本不认识的类型：静默跳过而不是崩掉整个首页。
    if (type == null) return const SizedBox.shrink();

    final TileState? state = ref.watch(
      tileStateProvider((catId: tile.catId, type: type)),
    );

    return CreamCard(
      onTap: onOpenRecord == null
          ? null
          : () {
              final RenderBox? box = context.findRenderObject() as RenderBox?;
              if (box == null || !box.hasSize) return;
              final Offset topLeft = box.localToGlobal(Offset.zero);
              onOpenRecord!(
                catId: tile.catId,
                type: type,
                sourceRect: topLeft & box.size,
              );
            },
      child: TileContent(
        type: type,
        state: state,
        accent: accent,
        isWide: tile.size == TileSize.wide,
      ),
    );
  }
}
