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

/// 指针位置对应的插入下标：应该插到 [layout] 的第几块**之前**。返回 `[0, n]`。
///
/// **[layout] 必须是「不含被拖那一块」的其余 n−1 块的布局。** 这是防抽动的
/// 关键：若把被拖磁贴自己也排进去，它换到新下标后会改变贪心换行的结果、把
/// 自己的中心挪离指针，于是「换回去」反而更近——指针不动，顺序就在两个排列
/// 之间每帧来回翻，每块磁贴被中途重定目标、反向飞回，看着就是抽动。
///
/// 排除自己之后，结果只取决于指针与其余磁贴，而后者在一次拖拽期间相对顺序
/// 不变，所以「算下标 → 换位 → 重排 → 再算下标」这个闭环一轮就到不动点。
/// `test/features/tile_layout_test.dart` 的「拖拽闭环的收敛性」锁住这一点。
int insertionIndexFor({
  required TileLayout layout,
  required Offset localPosition,
  double gap = kTileGap,
  double tileHeight = kTileHeight,
}) {
  final double pitch = tileHeight + gap;
  int index = 0;
  for (final TileSlot slot in layout.slots) {
    if (_precedes(slot.rect, localPosition, pitch)) index++;
  }
  return index;
}

/// 阅读顺序上 [rect] 是否排在指针之前：先比行，同行再比水平中心。
///
/// 行用 pitch 分桶而不是拿 rect 的垂直范围去判断，这样指针落在两行之间那
/// 12px 间隙里也有确定答案，不会出现死区。
bool _precedes(Rect rect, Offset pointer, double pitch) {
  final int slotRow = (rect.top / pitch).round();
  final int pointerRow = (pointer.dy / pitch).floor();
  if (slotRow != pointerRow) return slotRow < pointerRow;
  return rect.center.dx < pointer.dx;
}
