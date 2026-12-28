import 'dart:async';
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tile_snapshot/diagnostic.dart';
import 'package:tile_snapshot/home.dart';
import 'package:tile_snapshot/main.dart';
import 'package:tile_snapshot/planner.dart';
import 'package:tile_snapshot/round.dart';

class _Projection extends MethodChannel {
  _Projection() : super('test/frames');

  Future<dynamic> Function(MethodCall)? handler;
  final requests = <(String, int)>[];
  final pixels = Uint8List(320 * 590 * 4)
    ..[0] = 73
    ..[3] = 255;
  bool superseded = false;

  @override
  void setMethodCallHandler(Future<dynamic> Function(MethodCall)? callback) {
    handler = callback;
  }

  @override
  Future<T?> invokeMethod<T>(String method, [dynamic arguments]) async {
    requests.add((method, arguments as int));
    return superseded ? null : pixels as T;
  }

  Future<dynamic> send(String method, [Object? args]) =>
      handler!(MethodCall(method, args));

  Future<dynamic> scan(int id, {String? json}) => send('liveBoard', {
        'id': id,
        'timing': {
          'phase': 'flutter',
          'scan': 47,
          'settle': 164,
          'total': 211,
          'wait': 164,
          'scans': 1,
        },
        'w': 320,
        'h': 590,
        'json': json ??
            jsonEncode({
              'w': 320,
              'h': 590,
              'trayY': 450,
              'pitch': 32,
              'error': '',
              'hand': [1, 2],
              'cards': [
                [80, 120, 32, 1, 0]
              ],
              'observed': [
                {'face': 1, 'x': 80, 'y': 120, 'parents': []}
              ]
            }),
      });
}

class _Scoring extends Planner {
  Map<String, dynamic> advice = {'verifiedSteps': 69, 'index': 0};
  bool fail = false;
  Completer<void>? calculating;
  @override
  Future<Uint8List?> templates() async => null;
  @override
  Future<Map<String, dynamic>> send(Board? b,
      [Map<String, dynamic> options = const {}, PlanProgress? progress]) async {
    progress?.call(PlanStage.match, null);
    progress?.call(PlanStage.match, 12);
    progress?.call(PlanStage.score, null);
    if (calculating != null) await calculating!.future;
    progress?.call(PlanStage.score, 86);
    if (fail) throw 'planner';
    return advice;
  }
}

void main() {
  late _Projection service;
  late _Scoring planner;
  Future<void> start(WidgetTester t) async {
    service = _Projection();
    planner = _Scoring();
    await t.pumpWidget(MaterialApp(
        home: ReviewPage(grab: null, live: service, planner: planner)));
    await service.send('liveStarted');
    await t.pump();
  }

  AssistantHome home(WidgetTester t) =>
      t.widget<AssistantHome>(find.byType(AssistantHome));

  testWidgets('P05 captures a running score and the matching parsed board',
      (t) async {
    await start(t);
    planner.calculating = Completer<void>();
    final pending = service.scan(42);
    await t.pump(const Duration(seconds: 10));
    await service.send('liveWarning', {
      'id': 42,
      'cause': 'timeout',
      'text': '提示更新超时',
      'w': 320,
      'h': 590,
      'pixels': service.pixels,
      'timing': {
        'phase': 'flutter',
        'scan': 47,
        'settle': 164,
        'flutter': 1500,
        'total': 1711,
        'wait': 10002,
        'scans': 4,
      },
    });
    await t.pump();
    final issue = home(t).issue!;
    expect(issue.code, 'P05');
    expect(issue.frame!.board.trayY, 450);
    expect(issue.frame!.pixels, same(service.pixels));
    final report = Diagnostic(issue, {}, 16);
    final facts = report.facts;
    expect(facts, contains('底槽 Y=450'));
    expect(facts, contains('累计等待 10002 ms  ·  扫描 4 次  ·  本帧 1711 ms'));
    expect(facts, contains('牌面识别 47 ms'));
    expect(facts, contains('等待稳定 164 ms'));
    expect(facts, contains('图案匹配 12 ms'));
    expect(facts, matches(RegExp(r'策略评分 \d+ ms（进行中）')));
    expect(facts, contains('悬浮绘制 未开始'));
    expect(facts, isNot(contains('识别阶段 scan')));
    await t.runAsync(() async {
      final codec = await ui.instantiateImageCodec(await report.encode());
      final png = (await codec.getNextFrame()).image;
      expect(png.width, 320);
      expect(png.height, greaterThan(590));
      expect((await png.toByteData())!.getUint8(0), service.pixels.first);
      png.dispose();
      codec.dispose();
    });
    planner.calculating!.complete();
    await pending;
    await t.pump();
    report.recordDisplay(42, {'phase': 'done', 'draw': 9, 'total': 2345});
    expect(report.facts, facts);
    expect(home(t).issue, isNull);
  });

  testWidgets(
      'a pending native scan has timing only, with no previous board or pixels',
      (t) async {
    await start(t);
    await service.scan(10);
    await service.send('liveWarning', {
      'id': 11,
      'cause': 'timeout',
      'text': '提示更新超时',
      'w': 320,
      'h': 590,
      'timing': {
        'phase': 'scan',
        'scan': 8102,
        'total': 8102,
        'wait': 10001,
        'scans': 2,
      },
    });
    await t.pump();
    final report = Diagnostic(home(t).issue!, {}, 16);
    expect(report.facts, contains('牌面识别 8102 ms（进行中）'));
    expect(report.facts, contains('等待稳定 未开始'));
    expect(report.facts, isNot(contains('底槽')));
    expect(report.issue.frame, isNull);
    expect(service.requests, isEmpty);
  });

  testWidgets(
      'P05 before delivery does not borrow tray or timing from a prior frame',
      (t) async {
    await start(t);
    await service.scan(7);
    await service.send('liveWarning', {
      'id': 8,
      'cause': 'timeout',
      'text': '提示更新超时',
      'w': 320,
      'h': 590,
      'pixels': service.pixels,
      'timing': {
        'phase': 'settle',
        'scan': 25,
        'settle': 103,
        'total': 128,
        'wait': 10000,
        'scans': 12,
      },
    });
    await t.pump();
    final report = Diagnostic(home(t).issue!, {}, 16);
    expect(report.facts, contains('等待稳定 103 ms（进行中）'));
    expect(report.facts, contains('图案匹配 未开始'));
    expect(report.facts, isNot(contains('底槽')));
    expect(report.facts, isNot(contains('识别阶段 scan')));
    expect(report.facts, isNot(contains('86 ms')));
    expect(report.issue.frame!.pixels, same(service.pixels));
  });

  testWidgets('only the first draw for this diagnostic updates display time',
      (t) async {
    await start(t);
    planner.fail = true;
    await service.scan(37);
    await t.pump();
    final report = Diagnostic(home(t).issue!, {}, 16);
    expect(report.facts, contains('策略评分 86 ms'));
    expect(report.facts, contains('确认异常帧'));
    final draw = {'phase': 'done', 'draw': 18, 'total': 1048};
    report.recordDisplay(36, draw);
    expect(report.facts, isNot(contains('绘制 18 ms')));
    report.recordDisplay(37, draw);
    report.recordDisplay(37, {...draw, 'draw': 60});
    expect(report.facts, contains('悬浮绘制 18 ms'));
    expect(report.facts, contains('本帧 1048 ms'));
    await service.send('liveDrawn', {'id': 37, 'timing': draw});
    expect(home(t).issue!.code, 'P03');
  });

  testWidgets('overlay warning includes finished scoring and pending draw',
      (t) async {
    await start(t);
    await service.scan(27);
    await service.send('liveWarning', {
      'id': 27,
      'cause': 'overlay',
      'text': '绘制异常',
      'pixels': service.pixels,
      'timing': {
        'phase': 'draw',
        'scan': 47,
        'settle': 164,
        'draw': 10001,
        'total': 10330,
        'wait': 10283,
        'scans': 1,
      },
    });
    await t.pump();
    final issue = home(t).issue!;
    expect(issue.code, 'H01');
    expect(issue.timing!.text, contains('悬浮绘制 10001 ms（进行中）'));
    expect(issue.timing!.text, contains('策略评分 86 ms'));
    expect(issue.timing!.text, contains('图案匹配 12 ms'));
  });

  testWidgets('Android pending move uses the ten second window', (t) async {
    await start(t);
    planner.advice = {'awaitingMove': true, 'outOfSync': true};
    await service.scan(4);
    await t.pump(const Duration(milliseconds: 9999));
    expect(home(t).issue, isNull);
    await t.pump(const Duration(milliseconds: 1));
    expect(home(t).issue!.code, 'P04');
    expect(home(t).issue!.timing!.id, 4);
  });

  testWidgets('Android P04 retains the original before the service releases it',
      (t) async {
    await start(t);
    planner.advice = {
      'awaitingMove': true,
      'outOfSync': true,
      'verifiedSteps': 69
    };
    expect((await service.scan(23))['settling'], true);
    expect(service.requests, [('errorPixels', 23)]);
    await t.pump();
    expect(home(t).issue, isNull);
    final banner = await service
        .send('liveWarning', {'id': 23, 'cause': 'move', 'text': '等待核对'});
    expect(banner['label'], contains('P04'));
    await t.pump(const Duration(seconds: 4));
    await service.send('liveStopped');
    await t.pump();
    expect(home(t).issue!.frame!.pixels, same(service.pixels));
    expect(service.requests, hasLength(1));
  });

  testWidgets(
      'a superseded Android verdict and a delayed warning cannot export',
      (t) async {
    await start(t);
    planner.advice = {'awaitingMove': true, 'outOfSync': true};
    service.superseded = true;
    expect(await service.scan(7), isNull);
    service.superseded = false;
    planner.advice = {'index': 0};
    await service.scan(8);
    await service
        .send('liveWarning', {'id': 7, 'cause': 'move', 'text': '等待核对'});
    await t.pump(const Duration(seconds: 4));
    expect(home(t).issue, isNull);
    expect(service.requests, [('errorPixels', 7)]);
  });

  testWidgets('a re-score failure uses only the matching Android board',
      (t) async {
    await start(t);
    await service.scan(18);
    await t.pump();
    expect(service.requests, isEmpty);
    planner.fail = true;
    home(t).onItem!('undo');
    await t.pump();
    expect(service.requests, [('storedPixels', 18)]);
    expect(home(t).issue!.code, 'P03');
    expect(home(t).issue!.frame!.pixels, same(service.pixels));
    expect(home(t).issue!.timing!.text, contains('策略评分 86 ms'));
  });

  for (final (cause, code) in [('overlay', 'H01'), ('timeout', 'P05')]) {
    testWidgets('Android $code uses the image attached to the warning',
        (t) async {
      await start(t);
      await service.scan(18);
      await service.send('liveWarning', {
        'id': cause == 'overlay' ? 18 : 19,
        'cause': cause,
        'text': '提示未更新',
        'w': 320,
        'h': 590,
        'pixels': service.pixels,
      });
      await t.pump();
      expect(home(t).issue!.code, code);
      expect(home(t).issue!.frame!.pixels, same(service.pixels));
      expect(service.requests, isEmpty);
      await service.scan(20);
      await t.pump();
      expect(home(t).issue, isNull);
    });
  }

  testWidgets('an overlay error never strips the original diagnostic',
      (t) async {
    await start(t);
    planner.fail = true;
    await service.scan(31);
    await service
        .send('liveWarning', {'id': 31, 'cause': 'overlay', 'text': '绘制失败'});
    await t.pump();
    expect(home(t).issue!.code, 'P03');
    expect(home(t).issue!.frame!.pixels, same(service.pixels));
  });

  testWidgets(
      'scan errors use native dimensions and blank warnings discard pixels',
      (t) async {
    await start(t);
    await service.scan(5, json: '{');
    await t.pump();
    expect(home(t).issue!.frame!.pixels, same(service.pixels));
    await service.send('liveWarning', {'cause': 'projection', 'text': '空画面'});
    await t.pump();
    expect(home(t).issue!.code, 'C02');
    expect(home(t).issue!.frame, isNull);
  });
}
