import 'package:cat_app/data/db/database.dart';
import 'package:drift/drift.dart';
import 'package:drift/native.dart';

/// 建一个内存数据库用于测试。
///
/// `closeStreamsSynchronously` 是 Drift 对 widget 测试的推荐设置：
/// 否则 tearDown 关库时仍在监听的 stream 会让测试框架报未处理异常。
AppDatabase createTestDatabase() => AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
