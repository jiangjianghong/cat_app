import 'db/database.dart';
import 'models/record_type.dart';
import 'repositories/cat_repository.dart';
import 'repositories/record_repository.dart';

/// 开发期种子数据。
///
/// **这是临时脚手架**：计划 3 会实现「首次启动引导创建第一只猫」的正式流程，
/// 届时删掉本文件。现在它的作用是让首页一启动就有真实数据可看，
/// 避免在验证磁贴渲染时还要先手动建猫。
class SeedService {
  const SeedService(this._cats, this._records);

  final CatRepository _cats;
  final RecordRepository _records;

  /// 库里一只猫都没有时插入示例数据。已有数据则什么都不做。
  Future<void> seedIfEmpty() async {
    final List<Cat> existing = await _cats.watchAll().first;
    if (existing.isNotEmpty) return;

    final DateTime now = DateTime.now();
    DateTime daysAgo(int d) => now.subtract(Duration(days: d));

    final Cat guru = await _cats.create(
      name: '咕噜',
      themeColorIndex: 0,
      birthday: DateTime(2024, 4, 15),
    );

    // 体重：四条递增，让磁贴能算出趋势
    for (final (int ago, double kg) in <(int, double)>[
      (28, 3.9),
      (21, 4.0),
      (14, 4.1),
      (3, 4.2),
    ]) {
      await _records.add(
        catId: guru.id,
        type: RecordType.weight,
        occurredAt: daysAgo(ago),
        numValue: kg,
      );
    }

    // 体内驱虫 87 天前，周期 90 天 —— 磁贴显示「还有 3 天」
    await _records.add(
      catId: guru.id,
      type: RecordType.dewormInternal,
      occurredAt: daysAgo(87),
      textValue: '大宠爱',
    );

    // 洗澡 12 天前，默认不提醒 —— 磁贴显示「12 天前」
    await _records.add(
      catId: guru.id,
      type: RecordType.bath,
      occurredAt: daysAgo(12),
    );

    // 疫苗 370 天前，周期 365 天 —— 磁贴显示逾期，触发柔红呼吸
    await _records.add(
      catId: guru.id,
      type: RecordType.vaccine,
      occurredAt: daysAgo(370),
      extra: const <String, Object?>{'kind': '猫三联'},
    );

    final Cat heitan = await _cats.create(name: '黑炭', themeColorIndex: 2);
    await _records.add(
      catId: heitan.id,
      type: RecordType.weight,
      occurredAt: daysAgo(5),
      numValue: 5.1,
    );
    await _records.add(
      catId: heitan.id,
      type: RecordType.bath,
      occurredAt: daysAgo(2),
    );
  }
}
