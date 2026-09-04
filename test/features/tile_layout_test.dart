import 'package:cat_app/data/db/database.dart';
import 'package:cat_app/data/models/enums.dart';
import 'package:cat_app/features/home/widgets/tile_layout.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// 只填布局关心的字段，时间戳给固定值。
Tile tile(String recordType, TileSize size, {int sortOrder = 0}) => Tile(
  id: 'tile-$recordType',
  catId: 'cat-1',
  recordType: recordType,
  size: size,
  sortOrder: sortOrder,
  createdAt: 0,
  updatedAt: 0,
);

void main() {
  const double width = 320;

  group('layoutTiles', () {
    test('空列表高度为 0', () {
      final TileLayout layout = layoutTiles(tiles: <Tile>[], width: width);
      expect(layout.slots, isEmpty);
      expect(layout.height, 0);
    });

    test('4 块 small 排成 2 行 2 列', () {
      final TileLayout layout = layoutTiles(
        tiles: <Tile>[
          tile('weight', TileSize.small),
          tile('bath', TileSize.small),
          tile('vaccine', TileSize.small),
          tile('checkup', TileSize.small),
        ],
        width: width,
      );

      expect(layout.slots[0].rect, const Rect.fromLTWH(0, 0, 154, 112));
      expect(layout.slots[1].rect, const Rect.fromLTWH(166, 0, 154, 112));
      expect(layout.slots[2].rect, const Rect.fromLTWH(0, 124, 154, 112));
      expect(layout.slots[3].rect, const Rect.fromLTWH(166, 124, 154, 112));
      expect(layout.height, 236); // 2 * 112 + 12
    });

    test('wide 落在右列时换行，前一行留下空位', () {
      final TileLayout layout = layoutTiles(
        tiles: <Tile>[
          tile('bath', TileSize.small),
          tile('weight', TileSize.wide),
        ],
        width: width,
      );

      expect(layout.slots[0].rect, const Rect.fromLTWH(0, 0, 154, 112));
      // wide 没有挤到 (166, 0)，而是换到第二行占满——第一行右半格空着。
      expect(layout.slots[1].rect, const Rect.fromLTWH(0, 124, 320, 112));
      expect(layout.height, 236);
    });

    test('8 格混排最多 5 行', () {
      final TileLayout layout = layoutTiles(
        tiles: <Tile>[
          tile('weight', TileSize.wide),
          tile('bath', TileSize.small),
          tile('temperature', TileSize.wide),
          tile('vaccine', TileSize.small),
          tile('checkup', TileSize.small),
          tile('brushing', TileSize.small),
        ],
        width: width,
      );

      expect(layout.slots.map((TileSlot s) => s.rect.top).toList(), <double>[
        0,
        124,
        248,
        372,
        372,
        496,
      ]);
      expect(layout.height, 608); // 5 * 112 + 4 * 12
    });

    test('宽度为 0 时不产出 slot，防止 LayoutBuilder 首帧算出负宽', () {
      final TileLayout layout = layoutTiles(
        tiles: <Tile>[tile('bath', TileSize.small)],
        width: 0,
      );
      expect(layout.slots, isEmpty);
    });
  });

  group('knownTiles', () {
    test('本版本不认识的 recordType 被过滤，不占 slot', () {
      final List<Tile> filtered = knownTiles(<Tile>[
        tile('weight', TileSize.small),
        tile('teleportation', TileSize.small), // 更高版本写下的类型
        tile('bath', TileSize.small),
      ]);

      expect(filtered.map((Tile t) => t.recordType).toList(), <String>[
        'weight',
        'bath',
      ]);

      final TileLayout layout = layoutTiles(tiles: filtered, width: width);
      expect(layout.slots, hasLength(2));
      expect(layout.height, 112); // 两块并排一行，没有幽灵格子
    });
  });

  group('insertionIndexFor', () {
    // slot0 = wide (0,0,320,112)，中心 (160,56)
    // slot1 = small (0,124,154,112)，中心 (77,180)
    final TileLayout layout = layoutTiles(
      tiles: <Tile>[
        tile('weight', TileSize.wide),
        tile('bath', TileSize.small),
      ],
      width: width,
    );

    test('指针在第 0 行 wide 的中心线上时插到最前面', () {
      expect(
        insertionIndexFor(layout: layout, localPosition: const Offset(160, 56)),
        0,
      );
    });

    test('指针落到第 1 行时排在 wide 之后', () {
      expect(
        insertionIndexFor(layout: layout, localPosition: const Offset(77, 180)),
        1,
      );
    });

    test('指针在第 1 行 small 的右边时排到它之后', () {
      // (243, 230) 落在第二行右半格——那里没有磁贴，但仍有确定答案。
      expect(
        insertionIndexFor(
          layout: layout,
          localPosition: const Offset(243, 230),
        ),
        2,
      );
    });

    test('指针落在网格下方插到末尾', () {
      expect(
        insertionIndexFor(
          layout: layout,
          localPosition: const Offset(160, 900),
        ),
        2,
      );
    });

    test('指针落在网格上方插到最前面', () {
      expect(
        insertionIndexFor(
          layout: layout,
          localPosition: const Offset(160, -50),
        ),
        0,
      );
    });

    test('空布局返回 0', () {
      expect(
        insertionIndexFor(layout: TileLayout.empty, localPosition: Offset.zero),
        0,
      );
    });
  });

  group('拖拽闭环的收敛性', () {
    /// 模拟 _onDragUpdate 的闭环：算索引 → 换位 → 重排 → 再算索引。
    ///
    /// 指针不动时这个循环必须收敛到不动点。不收敛就意味着 _order 每帧都在
    /// 翻，每块磁贴的 SlotTransition 每帧都被重定目标、中途反向——用户看到
    /// 的就是「抽动、位置先回退一点再到既定位置」。
    ({int rounds, List<String> order}) settleDrag({
      required List<Tile> order,
      required int dragIndex,
      required Offset pointer,
      double width = 320,
      int maxRounds = 20,
    }) {
      final List<Tile> work = order.toList();
      int from = dragIndex;

      for (int round = 0; round < maxRounds; round++) {
        // 与 _onDragUpdate 一致：判断用的布局不含被拖的那一块。
        final List<Tile> others = work.toList()..removeAt(from);
        final TileLayout layout = layoutTiles(tiles: others, width: width);
        final int to = insertionIndexFor(
          layout: layout,
          localPosition: pointer,
        );
        if (to == from) {
          return (
            rounds: round,
            order: work.map((Tile t) => t.recordType).toList(),
          );
        }
        work.insert(to, work.removeAt(from));
        from = to;
      }

      return (
        rounds: maxRounds,
        order: work.map((Tile t) => t.recordType).toList(),
      );
    }

    test('把 small 拖到 wide 换行留下的空位上时必须收敛', () {
      // [small, wide, small, small] 的第一行右半格是空的（wide 换行留下的洞）。
      // 指针停在那个洞的中心 (243, 56)。
      final result = settleDrag(
        order: <Tile>[
          tile('bath', TileSize.small),
          tile('weight', TileSize.wide),
          tile('vaccine', TileSize.small),
          tile('checkup', TileSize.small),
        ],
        dragIndex: 0,
        pointer: const Offset(243, 56),
      );

      expect(
        result.rounds,
        lessThan(20),
        reason: '指针不动却一直在换位，说明闭环在两个顺序之间来回跳',
      );
      expect(
        result.rounds,
        lessThanOrEqualTo(1),
        reason: '排除被拖那块之后，目标下标与它当前位置无关，应当一轮到不动点',
      );
      expect(
        result.order,
        <String>['weight', 'bath', 'vaccine', 'checkup'],
        reason: '那个洞按设计填不了，small 应当落到 wide 之后',
      );
    });
  });
}
