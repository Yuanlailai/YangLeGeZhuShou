import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tile_snapshot/home.dart';
import 'package:tile_snapshot/main.dart';
import 'package:tile_snapshot/planner.dart';
import 'package:tile_snapshot/policy_runtime.dart';
import 'package:tile_snapshot/round.dart';
import 'package:tile_snapshot/session.dart';

final _modules = {
  for (final f in Directory('policy').listSync().whereType<File>())
    f.uri.pathSegments.last: f.readAsStringSync()
};

// Two windows owned by one client, with identical geometry and face IDs.
const a = (handle: 70, pid: 31);
const b = (handle: 76, pid: 31);
final _patterns = [
  for (var i = 0; i < 12; i++)
    for (var j = 0; j < 256; j++) ...[25 + 60 * (i % 4), 25 + 60 * (i ~/ 4), 80]
].map((v) => v.toRadixString(16).padLeft(2, '0')).join();

Board _at(WindowKey key, int picks, {bool manual = true, List<int>? tray}) {
  final cards = [
    for (int i = picks; i < 12; i++)
      {
        'x': 135 + 135 * (i % 5),
        'y': 360 + 135 * (i ~/ 5),
        'face': i + 1,
        'parents': <int>[],
        'reserve': false,
        'blind': false,
        'marked': false,
      }
  ];
  return Board({
    'w': 900,
    'h': 1680,
    'trayY': 1315,
    'pitch': 90,
    'error': '',
    'hand': tray ?? [for (int i = 1; i <= picks; i++) i],
    'buttons': [1, 1, 1],
    'observed': cards,
    'patterns': _patterns,
    'cards': [
      for (final c in cards) [c['x'], c['y'], 90, c['face'], 0]
    ]
  }, client: key.handle, ownerPid: key.pid, selectedPid: manual ? key.pid : 0);
}

class _Inline extends Planner {
  final play = Play(PolicyRuntime(_modules, null));

  @override
  Future<Map<String, dynamic>> send(Board? board,
          [Map<String, dynamic> options = const {},
          PlanProgress? progress]) async =>
      play.analyze(board!, options, progress: progress);

  @override
  void close() {
    play.engine.close();
    super.close();
  }
}

void main() {
  if (!Platform.environment.containsKey('TILE_LIBRARY')) return;

  Play start([Directory? folder]) {
    final engine = PolicyRuntime(_modules, folder);
    addTearDown(engine.close);
    return Play(engine);
  }

  test('changing selection mode preserves a game but changing owner does not',
      () {
    final play = start();
    play.analyze(_at(a, 0), {});
    final auto = _at(a, 1, manual: false);
    expect(play.analyze(auto, {})['verifiedSteps'], 1);
    final recycled = _at((handle: a.handle, pid: 42), 1, manual: false);
    expect(auto.sameAs(recycled), isFalse);
    expect(play.analyze(recycled, {})['verifiedSteps'], 0);
    expect(play.analyze(_at(a, 1), {})['verifiedSteps'], 1);
  });

  testWidgets(
      'worker reports separate match and score intervals on the request port',
      (t) async {
    await t.runAsync(() async {
      final planner = Planner(memoryOnly: true);
      final events = <(PlanStage, int?)>[];
      try {
        final result = await planner.send(
            _at(a, 0), const {}, (stage, ms) => events.add((stage, ms)));
        expect(result['verifiedSteps'], 0);
        expect(events.map((e) => (e.$1, e.$2 != null)), [
          (PlanStage.match, false),
          (PlanStage.match, true),
          (PlanStage.score, false),
          (PlanStage.score, true)
        ]);
        expect(events[1].$2, greaterThanOrEqualTo(0));
        expect(events[3].$2, greaterThanOrEqualTo(0));
      } finally {
        planner.close();
      }
    });
  });

  testWidgets(
      'the planner worker routes a queued reset to its requested window',
      (t) async {
    await t.runAsync(() async {
      final planner = Planner(memoryOnly: true);
      try {
        for (final key in [a, b]) {
          await planner.send(_at(key, 0));
          await planner.send(_at(key, 1));
        }
        await planner.send(null, {'window': a});
        expect((await planner.send(_at(b, 1)))['verifiedSteps'], 1);
        expect((await planner.send(_at(a, 1)))['verifiedSteps'], 0);
      } finally {
        planner.close();
      }
    });
  });

  test(
      'clearing an inactive window leaves the other inventory and checkpoint intact',
      () {
    final play = start();
    for (final key in [a, b]) {
      play.analyze(_at(key, 0), {});
      play.analyze(_at(key, 1), {});
    }
    play.analyze(_at(b, 1), {
      'items': {'undo': false}
    });
    final bank = play.bank;
    play.finish(window: a);
    expect(play.engine.exists('round-v1.json'), isFalse);
    expect(play.bank, same(bank));
    final other = play.analyze(_at(b, 1), {});
    expect(other['inventory']['undo'], isFalse);
    expect(other['verifiedSteps'], 1);
    expect(play.engine.exists('round-v1.json'), isTrue);
    final reset = play.analyze(_at(a, 1), {});
    expect(reset['inventory']['undo'], isTrue);
    expect(reset['verifiedSteps'], 0);
  });

  test('both windows resume on a shared map without reverting newer learning',
      () {
    final dir = Directory.systemTemp.createTempSync('tile-window-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final play = start(dir);
    for (final (key, step) in [(a, 0), (a, 1), (b, 0), (b, 1), (b, 2)]) {
      final result = play.analyze(_at(key, step), {});
      expect(result['verifiedSteps'], step);
      if (key == b && step == 0) expect(result['matched'], isTrue);
    }
    final map = dir
        .listSync()
        .whereType<File>()
        .singleWhere((f) => f.uri.pathSegments.last.startsWith('manual-v1-'));
    final latest = map.readAsStringSync();
    play.engine.close();
    final restarted = start(dir);
    expect(restarted.analyze(_at(a, 1), {})['verifiedSteps'], 1);
    expect(restarted.analyze(_at(a, 0), {})['usedItem'], 'undo');
    expect(map.readAsStringSync(), latest);
    expect(restarted.analyze(_at(b, 2), {})['verifiedSteps'], 2);
    restarted.engine.close();
    // A replacement skin invalidates even checkpoints not yet loaded.
    start(dir).finish(clearPatterns: true);
    expect(dir.listSync().map((f) => f.path), [map.path]);
  });

  test('startup retires closed clients and never assigns an unowned checkpoint',
      () {
    final dir = Directory.systemTemp.createTempSync('tile-window-');
    addTearDown(() => dir.deleteSync(recursive: true));
    final play = start(dir);
    for (final key in [defaultWindow, a, b]) {
      play.analyze(_at(key, 0), {});
      play.analyze(_at(key, 1), {});
    }
    play.engine.close();
    final engine = PolicyRuntime(_modules, dir);
    addTearDown(engine.close);
    final live = {b};
    final restarted = Play(engine, isOpen: live.contains);
    expect(engine.exists('round-v1.json'), isTrue);
    expect(restarted.analyze(_at(b, 1), {})['verifiedSteps'], 1);
    live
      ..remove(b)
      ..add(a);
    expect(restarted.analyze(_at(a, 1), {})['verifiedSteps'], 0);
    engine.selectWindow(b);
    expect(engine.exists('round-v1.json'), isFalse);
  });

  testWidgets('switching A to B and back cannot spend undo or cause P01',
      (t) async {
    var board = _at(a, 0);
    final pixels = Uint8List(board.width * board.height * 4);
    await t.pumpWidget(MaterialApp(
        home: ReviewPage(
      planner: _Inline(),
      loadWindows: () async => [
        for (final k in [a, b])
          (
            handle: k.handle,
            pid: k.pid,
            title: 'Game${k.handle}',
            width: 900,
            height: 1680,
            x: 0,
            y: 0
          )
      ],
      grab: (_, last) async =>
          (board: board, pixels: last?.sameAs(board) == true ? null : pixels),
    )));
    AssistantHome home() => t.widget<AssistantHome>(find.byType(AssistantHome));
    Future<void> wait() async {
      for (int i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 365));
      }
    }

    Future<void> choose(String title, Board next) async {
      await t.tap(find.text('选择窗口'));
      await t.pumpAndSettle();
      board = next;
      await t.tap(find.text(title));
      await t.pumpAndSettle();
      await wait();
    }

    await choose('Game70', board);
    await t.tap(find.text('启动提示'));
    await wait();
    board = _at(a, 1);
    await wait();
    expect(home().stats['verifiedSteps'], 1);
    await choose('Game76', _at(b, 2));
    expect(home().stats['verifiedSteps'], 0);
    await choose('Game70', _at(a, 1));
    expect(home().stats['verifiedSteps'], 1);
    expect(home().inventory['undo'], isTrue);
    await choose('自动查找', _at(a, 1, manual: false));
    expect(home().stats['verifiedSteps'], 1);
    board = _at((handle: 88, pid: 31), 6, manual: false, tray: [3, 4, 5, 6]);
    await t.pump(const Duration(milliseconds: 365));
    expect(home().stats, isEmpty);
    expect(home().onReset, isNull);
    await wait();
    expect(home().stats['verifiedSteps'], 0);
    expect(home().issue, isNull);
    await t.tap(find.text('停止提示'));
    await t.pump();
  }, skip: !Platform.isWindows);
}
