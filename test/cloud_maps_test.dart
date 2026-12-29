import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart' show MaterialApp, Size, SizedBox;
import 'package:flutter_test/flutter_test.dart';
import 'package:tile_snapshot/cloud_maps.dart';
import 'package:tile_snapshot/main.dart';
import 'package:tile_snapshot/planner.dart';
import 'package:tile_snapshot/policy_runtime.dart';
import 'package:tile_snapshot/session.dart';
import 'cloud_boards.dart';

const day = '2026-12-25';
final fixture = File('test/fixtures/$day.json.gz').readAsBytesSync();
typedef Json = Map<String, dynamic>;

Future<Json> lightningMaps(int total, int goal) {
  final data = jsonDecode(utf8.decode(gzip.decode(fixture)));
  final world = data['world'];
  world['mode'] = 'gold';
  world['colorPool'] = {};
  world['colorSlots'] = [];
  world['counts']['1'] -= total;
  world['counts']['17'] = total;
  world['lightningSlots'] = List.generate(9, (i) => i + 100);
  world['lightningInPool'] = total - 9;
  world['collectCount'] = goal;
  return decodeCloudMaps(
      Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(data)))), day);
}

Json opening([String kind = 'daily']) => {
      'cards': cloudOpening(kind).observed,
      'tray': <int>[],
      'pitch': 90,
      'items': {for (final key in items.keys) key: true},
      'rules': 'auto',
      'spent': [],
      'colorFaces': [],
    };

void main() {
  final native = Platform.environment['TILE_LIBRARY'] != null;
  late File cache;
  late Json maps;
  setUp(() async {
    final tmp = await Directory.systemTemp.createTemp('cloud-test-');
    addTearDown(() => tmp.delete(recursive: true));
    cache = File('${tmp.path}/maps.gz');
    maps = await decodeCloudMaps(fixture, day);
  });
  test('the Beijing day rolls over at 16:00 UTC, even across years', () {
    expect(mapDay(DateTime.utc(2026, 12, 31, 15, 59, 59)), '2026-12-31');
    expect(mapDay(DateTime.utc(2026, 12, 31, 16)), '2027-01-01');
  });
  test('offline review choices are optional and scoped to ordinary maps',
      () async {
    final data = jsonDecode(utf8.decode(gzip.decode(fixture)));
    Future<Json> decode() => decodeCloudMaps(
        Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(data)))), day);
    const choice = {'layout': '276-12-34', 'plan': 'late'};
    data['daily']['reviewV1'] = {
      ...choice,
      'weights': [1, 2]
    };
    data['world']['reviewV1'] = choice;
    final decoded = await decode();
    expect(decoded['daily']['reviewV1'], choice);
    expect(decoded['world'].containsKey('reviewV1'), isFalse);
    for (final invalid in [
      null,
      'late',
      {...choice, 'plan': 'invalid'},
      {...choice, 'layout': 1},
      {...choice, 'layout': 'x' * 27}
    ]) {
      data['daily']['reviewV1'] = invalid;
      expect((await decode())['daily'].containsKey('reviewV1'), isFalse);
    }
  });
  test('only the validated lightning allowance reaches the planner', () async {
    for (final kind in ['daily', 'world']) {
      expect(maps[kind], isNot(contains('lightningAllowance')));
    }
    final gold = (await lightningMaps(12, 10))['world'] as Json;
    expect(gold.keys,
        unorderedEquals(['mode', 'layout', 'colors', 'lightningAllowance']));
    expect(gold['lightningAllowance'], 2);
    expect((await lightningMaps(15, 10))['world']['lightningAllowance'], 5);
    await expectLater(lightningMaps(12, 13), throwsFormatException);
  });
  testWidgets('startup, automatic retry, manual retry and the map details',
      (tester) async {
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.binding.setSurfaceSize(const Size(360, 590));
    final today = mapDay(DateTime.now());
    final n = int.parse(today.substring(8));
    final data = jsonDecode(utf8.decode(gzip.decode(fixture)));
    data['date'] = today;
    data['daily']['level'] = 90000 + n;
    data['world']['level'] = 100000 + n;
    var requests = 0;
    final cloud = CloudMaps(() async => throw const FileSystemException(),
        get: (uri) async {
      if (++requests <= 5) throw const HttpException('GitHub 404');
      return Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(data))));
    });
    await tester
        .pumpWidget(MaterialApp(home: ReviewPage(grab: null, cloud: cloud)));
    await tester.pumpAndSettle();
    expect(requests, 2);
    await tester.pump(const Duration(minutes: 30));
    await tester.pumpAndSettle();
    expect(requests, 4);
    await tester.tap(find.text('重试同步'));
    await tester.pumpAndSettle();
    expect(requests, 6);
    expect(find.textContaining('已匹配'), findsNothing);
    await tester.tap(find.text('云图已同步'));
    await tester.pumpAndSettle();
    expect(find.textContaining('276 个牌位'), findsOneWidget);
    expect(find.textContaining('267 个牌位'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    expect(tester.takeException(), isNull);
  });
  test('GitHub base64, same-day offline cache, no stale fallback', () async {
    final requests = <Uri>[];
    final client = CloudMaps(() async => cache, get: (uri) async {
      requests.add(uri);
      if (requests.length > 1) throw const SocketException('offline');
      return utf8.encode(jsonEncode({
        'name': '$day.json.gz',
        'size': fixture.length,
        'encoding': 'base64',
        'content': base64Encode(fixture)
            .replaceFirstMapped(RegExp('.{60}'), (m) => '${m[0]}\n')
      }));
    });
    final result = await client.load(day);
    expect(result?['daily']['layout'], hasLength(276));
    expect(result?['world']['layout'], hasLength(267));
    expect(result?['world']['colors'], hasLength(24));
    expect(await client.load(day), equals(result));
    expect(requests.single.toString(),
        'https://api.github.com/repos/huanGrass/YangLeGeZhuShou-Maps/contents/2026-12-25.json.gz?ref=main');
    expect(await client.load('2026-12-26'), isNull);
    expect(requests, hasLength(3));
    expect(await cache.readAsBytes(), fixture);
  });
  test('corrupt cache and rate-limited API recover from raw', () async {
    await cache.writeAsBytes([1, 2]);
    final requests = <Uri>[];
    final client = CloudMaps(() async => cache, get: (uri) async {
      requests.add(uri);
      if (uri.host == 'api.github.com') throw const HttpException('GitHub 403');
      return fixture;
    });
    expect(await client.load(day), isNotNull);
    expect(requests.last.toString(),
        'https://raw.githubusercontent.com/huanGrass/YangLeGeZhuShou-Maps/main/$day.json.gz');
    expect(await cache.readAsBytes(), fixture);
  });
  test('malformed layout, counts, dates and oversized files cannot enter cache',
      () async {
    final raw = jsonDecode(utf8.decode(gzip.decode(fixture)));
    for (final edit in <void Function(dynamic)>[
      (d) => d['version'] = 2,
      (d) => d['date'] = '2026-11-25',
      (d) => d['world']['level'] = 100024,
      (d) => d['world']['colorSlots'][0] = 96,
      (d) => d['daily']['counts']['1'] = 18,
      (d) => d['world']['slots'][1] = d['world']['slots'][0],
      (d) => d['daily']['slots'][0][2] = 1,
      (d) => d['world']['lightningInPool'] = 3,
      (d) => d['extra'] = ' ' * 300000,
    ]) {
      final data = jsonDecode(jsonEncode(raw));
      edit(data);
      final bytes =
          Uint8List.fromList(gzip.encode(utf8.encode(jsonEncode(data))));
      expect(
          await CloudMaps(() async => cache, get: (_) async => bytes).load(day),
          isNull);
      expect(await cache.exists(), isFalse);
    }
  });

  final sources = {
    for (final f in Directory('policy').listSync().whereType<File>())
      f.uri.pathSegments.last: f.readAsStringSync()
  };
  PolicyRuntime engine({bool cloud = true}) {
    final runtime = PolicyRuntime(sources, cache.parent);
    if (cloud) runtime.cloudMaps = maps;
    addTearDown(runtime.close);
    return runtime;
  }

  test('multi-step is optional on a cached position and stops at six', () {
    final runtime = engine();
    final view = opening();
    var i = 0;
    for (final card in view['cards']) {
      card['face'] = i++ ~/ 3 + 1;
    }
    final single = runtime.evaluate(view);
    expect(single, isNot(contains('multiPick')));
    final enabled = {...view, 'multiStep': true};
    final group = runtime.evaluate(enabled);
    final picks = group['multiPick'] as List;
    expect(picks, hasLength(6));
    expect(picks.toSet(), hasLength(6));
    expect(picks.first, single['index']);
    expect(group['scores'], single['scores']);
    expect(group['steps'], single['steps']);
    expect(runtime.evaluate(view), isNot(contains('multiPick')));
    expect(runtime.evaluate(enabled)['multiPick'], picks);
  }, skip: !native);

  test('multi-step shortens the route and skips special maps', () {
    final runtime = engine();
    final daily = runtime.evaluate({...opening(), 'multiStep': true});
    expect(daily['multiPick'], hasLength(4));
    final world = runtime.evaluate({...opening('world'), 'multiStep': true});
    expect(world, isNot(contains('multiPick')));
  }, skip: !native);

  test('only matched gold maps with up to two misses start urgent', () async {
    final runtime = PolicyRuntime({
      ...sources,
      'entry.mjs': r'''
import {ManualHistory} from './screen_learning.mjs';
import {attachCloud} from './cloud_map.mjs';
import {PlayHint} from './screen_strategy.mjs';
globalThis.advise=message=>{
    const view=JSON.parse(message), history=new ManualHistory(null,view);
    attachCloud(history,view);
    const hint=new PlayHint(view,history);
    const result=hint.advise(view);
    const options=hint.session.base.options;
    return JSON.stringify({cloud:result.cloudMap,limit:options.planGold.limit,
        urgent:options.clock===options.timers.urgent});
};
'''
    }, null);
    addTearDown(runtime.close);
    final view = opening('world');
    view['cards'][0]['face'] = 17;
    view['cards'][0]['gold'] = 4;
    for (final (total, goal, urgent) in [
      (12, 10, true),
      (12, 9, false),
      (15, 13, true),
      (15, 10, false),
      (18, 10, false),
      (12, 12, true),
    ]) {
      runtime.cloudMaps = await lightningMaps(total, goal);
      final result = runtime.evaluate(view);
      expect(result['cloud']['lightningAllowance'], total - goal);
      expect(result['limit'], urgent ? 0 : 'auto');
      expect(result['urgent'], urgent);
    }
    final legacy = await lightningMaps(12, 10);
    legacy['world'].remove('lightningAllowance');
    runtime.cloudMaps = legacy;
    expect(runtime.evaluate(view)['limit'], 'auto');
    runtime.cloudMaps = null;
    final local = runtime.evaluate(view);
    expect(local['cloud'], isNull);
    expect(local['limit'], 'auto');
  }, skip: !native);

  test('a resumed round keeps its matched lightning allowance offline',
      () async {
    maps = await lightningMaps(12, 10);
    final first = engine();
    expect(
        first.evaluate(opening('world'))['cloudMap']['lightningAllowance'], 2);
    final next = opening('world');
    // The top at (16,32) leaves all lower cards covered.
    final pick = next['cards'].removeAt(25);
    next['tray'] = [pick['face']];
    next['undoFace'] = pick['face'];
    expect(first.evaluate(next)['steps'], 1);
    first.close();
    final restored = engine(cloud: false).evaluate(next);
    expect(restored['steps'], 1);
    expect(restored['cloudMap']['lightningAllowance'], 2);
  }, skip: !native);

  for (final kind in ['daily', 'world']) {
    final daily = kind == 'daily';
    testWidgets('$kind through the Flutter planner at desktop and phone scales',
        (tester) async {
      await tester.runAsync(() async {
        for (final (width, pitch) in [(417, 41.7), (1080, 107.6)]) {
          final planner = Planner(memoryOnly: true)..cloudMaps = maps;
          try {
            final board = cloudOpening(kind, width: width, pitch: pitch);
              // Repeated captures need distinct samples for the eight faces.
              final stride = board.patterns.length ~/ 8;
              for (int i = 0; i < 8; i++) {
                board.patterns.fillRange(i * stride, (i + 1) * stride, 30 * i);
              }
            final result = await planner.send(board);
            board.apply(result);
            expect(result['cloudMap']?['kind'], kind);
            expect(result['known'], daily ? 276 : 267);
            expect(result['profile'], daily ? 'ordinary' : 'color');
            expect(result['complete'], true);
            expect(result['colorKnown'], daily ? 0 : 24);
            expect(board.best, isNotNull);
              expect(board.numbered, isEmpty);
              board.apply(await planner.send(board, {'multiStep': true}));
              if (daily) {
                expect(board.numbered, hasLength(4));
                expect(board.numbered.first, result['index']);
              } else {
                expect(board.numbered, isEmpty);
              }
              board.apply(await planner.send(board));
              expect(board.numbered, isEmpty);
          } finally {
            planner.close();
          }
        }
      });
    }, skip: !native);
  }
  test('a near miss, missing tile or occupied tray keeps local scoring', () {
    for (final edit in <void Function(Json)>[
      (v) => v['cards'][0]['x'] += 22,
      (v) => v['cards'].removeLast(),
      (v) => v['tray'] = [3],
      (v) => v['cards'][0]['marked'] = true,
    ]) {
      final v = opening();
      edit(v);
      final result = engine().evaluate(v);
      expect(result['cloudMap'], isNull);
      expect(result['index'], isNotNull);
    }
  }, skip: !native);
  test('late sync can attach at step zero and cannot replace a moving session',
      () {
    final e = engine(cloud: false);
    expect(e.evaluate(opening())['cloudMap'], isNull);
    e.cloudMaps = maps;
    expect(e.evaluate(opening())['cloudMap']['kind'], 'daily');
    final next = opening();
    final pick = next['cards'].removeAt(0);
    next['tray'] = [pick['face']];
    next['undoFace'] = pick['face'];
    expect(e.evaluate(next)['outOfSync'], true);
    // Removing (52,52) exposes two cards half a tile above and below it.
    for (final y in [48, 56]) {
      next['cards'].add(<String, dynamic>{
        ...pick,
        'y': (261 + y * 90 / 8).round(),
        'face': 3
      });
    }
    final after = e.evaluate(next);
    expect(after['outOfSync'], isNot(true));
    expect(after['steps'], 1);
    e.cloudMaps = null;
    expect(e.evaluate(next)['cloudMap']['kind'], 'daily');
    e.close();
    final restored = engine(cloud: false).evaluate(next);
    expect(restored['cloudMap']['kind'], 'daily');
    expect(restored['steps'], 1);
    expect(cache.parent.listSync().where((f) => f.path.contains('manual-v1-')),
        isEmpty);
  }, skip: !native);
}
