import 'dart:async';

import 'package:cat_app/data/models/record_type.dart';
import 'package:cat_app/features/home/tile_presentation.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> flushMicrotasks() => Future<void>.delayed(Duration.zero);

void main() {
  late TilePresentationController controller;
  late bool disposed;

  setUp(() {
    controller = TilePresentationController();
    disposed = false;
  });

  tearDown(() {
    if (!disposed) controller.dispose();
  });

  void disposeController() {
    controller.dispose();
    disposed = true;
  }

  test('同猫嵌套 lease 只在最后释放时呈现一次，所有 future 等实际呈现完成', () async {
    final originalWeight = Object();
    final originalBath = Object();
    final revisions = <RecordType, Object>{
      RecordType.weight: originalWeight,
      RecordType.bath: originalBath,
      RecordType.vaccine: Object(),
    };
    final requests = <TilePresentationRequest>[];
    final presented = Completer<bool>();
    controller.attach(
      Object(),
      catId: 'a',
      revisions: revisions,
      present: (request) {
        requests.add(request);
        return presented.future;
      },
    );
    final first = controller.acquire((catId: 'a', type: RecordType.weight));
    revisions[RecordType.weight] = Object();
    final second = controller.acquire((catId: 'a', type: RecordType.weight));
    final third = controller.acquire((catId: 'a', type: RecordType.bath));
    expect(controller.isHeld('a'), isTrue);

    final firstRelease = first.release(committed: true);
    var completed = 0;
    unawaited(firstRelease.then<void>((_) => completed++));
    await flushMicrotasks();
    expect(controller.isHeld('a'), isTrue);
    expect(requests, isEmpty);
    expect(completed, 0);

    final secondRelease = second.release(committed: true, animate: true);
    unawaited(secondRelease.then<void>((_) => completed++));
    await flushMicrotasks();
    expect(controller.isHeld('a'), isTrue);
    expect(requests, isEmpty);
    expect(completed, 0);

    final thirdRelease = third.release(committed: true);
    unawaited(thirdRelease.then<void>((_) => completed++));
    expect(controller.isHeld('a'), isFalse);
    expect(requests, hasLength(1));
    expect(requests.single.baselines, <RecordType, Object>{
      RecordType.weight: originalWeight,
      RecordType.bath: originalBath,
    });
    expect(requests.single.animate, isTrue);
    expect(secondRelease, same(firstRelease));
    expect(thirdRelease, same(firstRelease));
    expect(first.release(), same(firstRelease));
    await flushMicrotasks();
    expect(completed, 0, reason: '释放 hold 不等于磁贴已经完成呈现');

    presented.complete(true);
    expect(
      await Future.wait([firstRelease, secondRelease, thirdRelease]),
      everyElement(isTrue),
    );
    expect(completed, 3);
    expect(requests, hasLength(1));
  });

  test('不同猫独立持有和呈现，后释放的猫可以先完成', () async {
    final aPresented = Completer<bool>();
    final bPresented = Completer<bool>();
    var aCalls = 0;
    var bCalls = 0;
    controller.attach(
      Object(),
      catId: 'a',
      revisions: {RecordType.weight: Object()},
      present: (_) {
        aCalls++;
        return aPresented.future;
      },
    );
    controller.attach(
      Object(),
      catId: 'b',
      revisions: {RecordType.weight: Object()},
      present: (_) {
        bCalls++;
        return bPresented.future;
      },
    );
    final a = controller.acquire((catId: 'a', type: RecordType.weight));
    final b = controller.acquire((catId: 'b', type: RecordType.weight));
    final aRelease = a.release(committed: true, animate: true);
    var aCompleted = false;
    unawaited(aRelease.then<void>((_) => aCompleted = true));
    expect(controller.isHeld('a'), isFalse);
    expect(controller.isHeld('b'), isTrue);
    expect(aCalls, 1);
    expect(bCalls, 0);

    final bRelease = b.release(committed: true, animate: true);
    bPresented.complete(true);
    expect(await bRelease, isTrue);
    expect(bCalls, 1);
    expect(aCompleted, isFalse);
    expect(controller.isHeld('b'), isFalse);
    aPresented.complete(true);
    expect(await aRelease, isTrue);
  });

  test('全部取消时移除 hold，不调用 presenter', () async {
    var calls = 0;
    controller.attach(
      Object(),
      catId: 'a',
      revisions: {RecordType.weight: Object()},
      present: (_) async {
        calls++;
        return true;
      },
    );
    final first = controller.acquire((catId: 'a', type: RecordType.weight));
    final second = controller.acquire((catId: 'a', type: RecordType.weight));
    final firstRelease = first.release(animate: true);
    var completed = false;
    unawaited(firstRelease.then<void>((_) => completed = true));
    await flushMicrotasks();
    expect(controller.isHeld('a'), isTrue);
    expect(completed, isFalse);

    final secondRelease = second.release();
    expect(controller.isHeld('a'), isFalse);
    expect(await firstRelease, isTrue);
    expect(await secondRelease, isTrue);
    expect(calls, 0);
  });

  test('取消的类型和动画请求不会混入成功提交的呈现', () async {
    final weightBaseline = Object();
    final requests = <TilePresentationRequest>[];
    controller.attach(
      Object(),
      catId: 'a',
      revisions: {RecordType.weight: weightBaseline, RecordType.bath: Object()},
      present: (request) async {
        requests.add(request);
        return true;
      },
    );
    final committed = controller.acquire((catId: 'a', type: RecordType.weight));
    final canceled = controller.acquire((catId: 'a', type: RecordType.bath));
    final firstRelease = committed.release(committed: true);
    final lastRelease = canceled.release(animate: true);
    expect(await firstRelease, isTrue);
    expect(await lastRelease, isTrue);
    expect(requests, hasLength(1));
    expect(requests.single.baselines, {RecordType.weight: weightBaseline});
    expect(requests.single.animate, isFalse);
    expect(controller.isHeld('a'), isFalse);
  });

  test('没有对应 grid 时不持有，也无需等待呈现', () async {
    final lease = controller.acquire((
      catId: 'missing',
      type: RecordType.weight,
    ));
    expect(controller.isHeld('missing'), isFalse);
    expect(await lease.release(committed: true, animate: true), isTrue);
    expect(controller.isHeld('missing'), isFalse);
  });

  test('对应类型不在 grid 中时不持有，也不会加入同猫已有 hold', () async {
    var calls = 0;
    final presented = Completer<bool>();
    controller.attach(
      Object(),
      catId: 'a',
      revisions: {RecordType.weight: Object()},
      present: (_) {
        calls++;
        return presented.future;
      },
    );
    final absent = controller.acquire((catId: 'a', type: RecordType.bath));
    expect(controller.isHeld('a'), isFalse);
    expect(await absent.release(committed: true, animate: true), isTrue);
    expect(calls, 0);

    final held = controller.acquire((catId: 'a', type: RecordType.weight));
    final absentDuringHold = controller.acquire((
      catId: 'a',
      type: RecordType.bath,
    ));
    expect(
      await absentDuringHold.release(committed: true, animate: true),
      isTrue,
    );
    expect(controller.isHeld('a'), isTrue);
    final heldRelease = held.release(committed: true);
    expect(controller.isHeld('a'), isFalse);
    expect(calls, 1, reason: '缺失类型的 lease 不应阻挡真实磁贴呈现');
    presented.complete(true);
    expect(await heldRelease, isTrue);
  });

  test('grid detach 后成功保存也回报 false，不触发已卸载 presenter', () async {
    final owner = Object();
    var calls = 0;
    controller.attach(
      owner,
      catId: 'a',
      revisions: {RecordType.weight: Object()},
      present: (_) async {
        calls++;
        return true;
      },
    );
    final lease = controller.acquire((catId: 'a', type: RecordType.weight));
    controller.detach(owner);
    expect(await lease.release(committed: true, animate: true), isFalse);
    expect(controller.isHeld('a'), isFalse);
    expect(calls, 0, reason: 'false 让调用端跳过完成粒子');
  });

  test('dispose 解开尚未释放完的 lease，之后释放不会再呈现', () async {
    var calls = 0;
    controller.attach(
      Object(),
      catId: 'a',
      revisions: {RecordType.weight: Object()},
      present: (_) async {
        calls++;
        return true;
      },
    );
    final first = controller.acquire((catId: 'a', type: RecordType.weight));
    final second = controller.acquire((catId: 'a', type: RecordType.weight));
    final firstRelease = first.release(committed: true, animate: true);
    disposeController();
    expect(controller.isHeld('a'), isFalse);
    expect(await firstRelease, isFalse);
    expect(await second.release(committed: true, animate: true), isFalse);
    expect(calls, 0);
  });

  test('presenter 同步抛错也会释放并回报 false', () async {
    controller.attach(
      Object(),
      catId: 'a',
      revisions: {RecordType.weight: Object()},
      present: (_) => throw StateError('surface is no longer usable'),
    );
    final lease = controller.acquire((catId: 'a', type: RecordType.weight));
    expect(await lease.release(committed: true, animate: true), isFalse);
    expect(controller.isHeld('a'), isFalse);
  });

  test('dispose 解开已开始但未结束的呈现，迟到的成功不会改变结果', () async {
    final presented = Completer<bool>();
    controller.attach(
      Object(),
      catId: 'a',
      revisions: {RecordType.weight: Object()},
      present: (_) => presented.future,
    );
    final lease = controller.acquire((catId: 'a', type: RecordType.weight));
    final release = lease.release(committed: true, animate: true);
    var completed = false;
    unawaited(release.then<void>((_) => completed = true));
    await flushMicrotasks();
    expect(completed, isFalse);
    disposeController();
    expect(await release, isFalse);
    presented.complete(true);
    await flushMicrotasks();
    expect(await lease.release(), isFalse);
  });
}
