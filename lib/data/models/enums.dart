/// 猫咪性别。
enum Gender { male, female, unknown }

/// 磁贴尺寸。[wide] 占 2 格，[small] 占 1 格；首页上限 8 格。
enum TileSize { small, wide }

extension TileSizeX on TileSize {
  /// 该尺寸占用的格子数，用于计算首页是否已满。
  int get slots => this == TileSize.wide ? 2 : 1;
}
