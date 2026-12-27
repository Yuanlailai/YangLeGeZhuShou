import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tile_snapshot/home.dart';
import 'package:tile_snapshot/main.dart';
import 'package:tile_snapshot/planner.dart';
import 'package:tile_snapshot/round.dart';

class _Projection extends MethodChannel {
  _Projection() : super('test/frames');

  Future<dynamic> Function(MethodCall)? handler;
  final requests = <(String, int)>[];
  final pixels = Uint8List(320 * 590 * 4)..[0] = 73;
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
  @override
  Future<Uint8List?> templates() async => null;
  @override
  Future<Map<String, dynamic>> send(Board? b,
      [Map<String, dynamic> options = const {}]) async {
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
