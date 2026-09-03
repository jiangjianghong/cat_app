import 'package:cat_app/data/models/record_draft.dart';
import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/features/record/forms/chips_form.dart';
import 'package:cat_app/features/record/forms/composite_form.dart';
import 'package:cat_app/features/record/forms/narrative_form.dart';
import 'package:cat_app/features/record/forms/numeric_form.dart';
import 'package:cat_app/features/record/forms/segmented_form.dart';
import 'package:cat_app/features/record/forms/time_only_form.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final DateTime now = DateTime(2026, 9, 3, 12);

  Widget harness(Widget child) => MaterialApp(home: Scaffold(body: child));

  testWidgets('numeric 表单显示体重单位并预定位最近值', (tester) async {
    final RecordDraft draft = RecordDraft.initial(
      catId: 'cat',
      type: RecordType.weight,
      now: now,
      initialNumValue: 4.2,
    );
    await tester.pumpWidget(harness(NumericForm(draft: draft)));
    expect(find.text('kg'), findsOneWidget);
    expect(find.text('4'), findsAtLeastNWidgets(1));
    expect(find.text('2'), findsAtLeastNWidgets(1));
  });

  testWidgets('chips 表单显示历史芯片并支持输入', (tester) async {
    final RecordDraft draft = RecordDraft.initial(
      catId: 'cat',
      type: RecordType.foodChange,
      now: now,
    );
    await tester.pumpWidget(
      harness(ChipsForm(draft: draft, suggestions: const <String>['皇家', '渴望'])),
    );
    expect(find.text('皇家'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
  });

  testWidgets('segmented、timeOnly、narrative、composite 按类型渲染字段', (tester) async {
    await tester.pumpWidget(harness(SegmentedForm(
      draft: RecordDraft.initial(catId: 'cat', type: RecordType.vaccine, now: now),
    )));
    expect(find.text('猫三联'), findsOneWidget);

    await tester.pumpWidget(harness(TimeOnlyForm(
      draft: RecordDraft.initial(catId: 'cat', type: RecordType.bath, now: now),
    )));
    expect(find.text('无需填写其他内容'), findsOneWidget);

    await tester.pumpWidget(harness(NarrativeForm(
      draft: RecordDraft.initial(catId: 'cat', type: RecordType.diary, now: now),
    )));
    expect(find.text('今天的心情'), findsOneWidget);

    await tester.pumpWidget(harness(CompositeForm(
      draft: RecordDraft.initial(catId: 'cat', type: RecordType.anomaly, now: now),
    )));
    expect(find.text('发生了什么'), findsOneWidget);
  });
}
