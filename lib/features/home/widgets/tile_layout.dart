import 'package:flutter/widgets.dart';

import '../../../data/db/database.dart';
import '../../../data/models/enums.dart';
import '../../../data/models/record_type.dart';

/// 磁贴高度与间距。TileGrid 与布局函数共用同一组常量。
const double kTileHeight = 112;
const double kTileGap = 12;

/// 一块磁贴在网格中的位置。
class TileSlot {
  const TileSlot({required this.tile, required this.rect});

  final Tile tile;
  final Rect rect;
}

/// [layoutTiles] 的结果：每块磁贴的矩形，以及网格总高度。
class TileLayout {
  const TileLayout({required this.slots, required this.height});

  final List<TileSlot> slots;

  /// 供 Stack 外层的 SizedBox 用。Stack 自己不会撑开高度。
  final double height;

  static const TileLayout empty = TileLayout(slots: <TileSlot>[], height: 0);
}

/// 过滤掉本版本不认识的 recordType。
///
/// 必须在喂给 [layoutTiles] 之前调用：否则这些行会分到 slot，
/// 页面上多出一个点不动的幽灵格子。过滤后 `_order`、`slots`、
/// [insertionIndexFor] 的返回值共用同一套下标，不需要做映射。
List<Tile> knownTiles(List<Tile> tiles) => tiles
    .where((Tile t) => RecordType.fromStorageKey(t.recordType) != null)
    .toList(growable: false);

/// 把按 sortOrder 排好的磁贴列表映射成矩形。
///
/// 2 列贪心：wide 占满一行，右列放不下就换行，留下的半行空位**就空着**——
/// 所见即 sortOrder，不把后面的 small 提上来填洞。
TileLayout layoutTiles({
  required List<Tile> tiles,
  required double width,
  double gap = kTileGap,
  double tileHeight = kTileHeight,
}) {
  if (tiles.isEmpty || width <= 0) return TileLayout.empty;

  final double smallWidth = (width - gap) / 2;
  final List<TileSlot> slots = <TileSlot>[];

  int row = 0;
  int col = 0; // 0 = 左列，1 = 右列

  for (final Tile tile in tiles) {
    if (tile.size == TileSize.wide) {
      if (col != 0) {
        row++; // 这一步正是空位的来源：前一行右半格被放弃
        col = 0;
      }
      slots.add(
        TileSlot(
          tile: tile,
          rect: Rect.fromLTWH(0, row * (tileHeight + gap), width, tileHeight),
        ),
      );
      row++;
    } else {
      slots.add(
        TileSlot(
          tile: tile,
          rect: Rect.fromLTWH(
            col * (smallWidth + gap),
            row * (tileHeight + gap),
            smallWidth,
            tileHeight,
          ),
        ),
      );
      if (col == 0) {
        col = 1;
      } else {
        row++;
        col = 0;
      }
    }
  }

  // 循环结束时 row 指向下一个待用行；col == 0 说明最后一行已经用满并换过行了。
  final int lastRow = col == 0 ? row - 1 : row;
  return TileLayout(
    slots: slots,
    height: (lastRow + 1) * tileHeight + lastRow * gap,
  );
}

/// 指针位置对应的插入索引：中心点离指针最近的那个 slot。
///
/// 取最近中心而不是「指针落在哪个矩形里」：混排会留空位、块之间还有
/// 间隙，矩形命中会有死区，指针飘进洞里就没有答案。最近中心永远给得出
/// 一个答案；又因为每次搬动后布局立即重算，它是收敛稳定的。
int insertionIndexFor({
  required TileLayout layout,
  required Offset localPosition,
}) {
  if (layout.slots.isEmpty) return 0;

  int best = 0;
  double bestDistance = double.infinity;

  for (final (int i, TileSlot slot) in layout.slots.indexed) {
    final double distance = (slot.rect.center - localPosition).distanceSquared;
    if (distance < bestDistance) {
      bestDistance = distance;
      best = i;
    }
  }
  return best;
}
