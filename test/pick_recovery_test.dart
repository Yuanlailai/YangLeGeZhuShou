import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:tile_snapshot/policy_runtime.dart';
import 'package:tile_snapshot/session.dart';

import 'reward_revival_test.dart' show frame, surface;
import 'strategy_test.dart' show Json, card, view;

void main() {
  final sources = {
    for (final f in Directory('policy').listSync().whereType<File>())
      f.uri.pathSegments.last: f.readAsStringSync()
  };
  late PolicyRuntime engine;
  setUp(() {
    engine = PolicyRuntime(sources, null);
    addTearDown(engine.close);
  });

  const log = 'round-v1.json';
  final anchors = [for (var i = 0; i < 5; i++) card(135 + i * 135, 810, i + 9)];
  final initial = [
    card(135, 405, 1),
    card(315, 405, 2),
    card(495, 405, 3),
    ...anchors
  ];

  for (final missing in [0, 2]) {
    test('4 to 4 after a missed full tray, $missing empty sites', () {
      final play = Play(engine);
      for (int i = 0; i <= 4; i++) {
        play.analyze(
            frame(surface.skip(i).toList(), [for (int j = 1; j <= i; j++) j]),
            {});
      }
      final after = [
        for (final c in surface.skip(4).take(3 - missing)) {...c, 'face': 12},
        ...surface.skip(7),
      ];
      final saved = engine.read(log);
      for (final bad in [
        frame(after, [4, 5, 6, 7], reserve: [1, 2, 8]),
        frame(after, [4, 5, 6, 7], reserve: [1, 2, 3], move: 0),
        frame(after, [4, 5, 6, 7], reserve: [1, 2, 3], move: -1),
        frame(after, [5, 4, 6, 7], reserve: [1, 2, 3]),
      ]) {
        final result = play.analyze(bad, {});
        expect(result['outOfSync'], true);
        expect(result['verifiedSteps'], 4);
        expect(result['inventory']['revive'], true);
        expect(engine.read(log), saved);
      }
      final good = frame(after, [4, 5, 6, 7], reserve: [1, 2, 3]);
      final result = play.analyze(good, {});
      expect(result['usedItem'], 'revive');
      expect(result['verifiedSteps'], 7);
      expect(result['recovered'], 3);
      expect(result['inventory']['revive'], false);
      expect(result['inventory']['move_out'], true);
      expect(play.analyze(good, {})['usedItem'], isNull);
      engine.close();
      final restored = Play(engine).analyze(good, {});
      expect(restored['verifiedSteps'], 7);
      expect(restored['inventory'], result['inventory']);
      expect(restored['scores'], result['scores']);
    });
  }

  test('two skipped picks can close a 5-slot tray and revive exactly once', () {
    final play = Play(engine);
    for (int i = 0; i <= 5; i++) {
      play.analyze(
          frame(surface.skip(i).toList(), [for (int j = 1; j <= i; j++) j]),
          {});
    }
    final after = surface.skip(7).toList();
    final result = play.analyze(
        frame(after, [4, 5, 6, 7], reserve: [1, 2, 3]), {'returned': true});
    expect(result['usedItem'], 'revive');
    expect(result['recovered'], 2);
    expect(result['verifiedSteps'], 7);
    final next = play.analyze(
        frame(after.sublist(1), [4, 5, 6, 7, 8], reserve: [1, 2, 3]), {});
    expect(next['verifiedSteps'], 8);
    expect(next['inventory']['move_out'], true);
    expect(next['inventory']['revive'], false);
    expect(next['usedItem'], isNull);
    expect(next['comparison'], isNull);
  });

  test('a confirmed single reserve layer cannot replace itself', () {
    final play = Play(engine);
    final cards = [...surface, card(135, 900, 1)];
    for (int i = 0; i <= 7; i++) {
      play.analyze(
          frame(cards.skip(i).toList(), [for (int j = 1; j <= i; j++) j]), {});
    }
    final after = cards.skip(7).toList();
    final revived =
        play.analyze(frame(after, [4, 5, 6, 7], reserve: [1, 2, 3]), {});
    expect(revived['usedItem'], 'revive');
    final next = frame(after, [4, 5, 6, 7, 1], reserve: [1, 2, 3]);
    final pick = play.analyze(next, {});
    expect(pick['verifiedSteps'], 8);
    expect(pick['inventory'], revived['inventory']);
    engine.close();
    final restored = Play(engine).analyze(next, {});
    expect(restored['verifiedSteps'], 8);
    expect(restored['scores'], pick['scores']);
  });

  test('late join cannot infer the depth of an unchanged reserve', () {
    final play = Play(engine);
    final cards = [
      ...initial,
      ...anchors.map((c) => {...c, 'y': 945})
    ];
    play.analyze(frame(cards, [4, 5, 6, 7], reserve: [1, 2, 3]), {});
    final result =
        play.analyze(frame(cards, [4, 5, 6, 7, 1], reserve: [1, 2, 3]), {});
    expect(result['outOfSync'], true);
    expect(result['verifiedSteps'], 0);
  });

  test('a vertical stack requires the whole measured suffix and a second pick',
      () {
    final stack = card(135, 405, 1, depth: 5);
    engine.evaluate(view([stack, ...initial.skip(1)], []));
    final saved = engine.read(log);
    Json after(Json top) => view([top, ...initial.skip(2)], [1, 2]);
    for (final bad in [
      card(135, 416, 1, depth: 4),
      card(135, 394, 1, depth: 3),
      card(135, 394, 1, depth: 5),
      card(135, 394, 1, depth: 4)..['stack']['path'][3] = [1, -2],
      card(146, 405, 1, depth: 4),
    ]) {
      expect(engine.evaluate(after(bad))['outOfSync'], true);
      expect(engine.read(log), saved);
    }
    final next = after(card(135, 394, 1, depth: 4));
    expect(engine.evaluate(next)['recovered'], 2);
    engine.close();
    expect(engine.evaluate(next)['steps'], 2);
  });

  test('same-site changes can witness a triple but not a shuffle or a new deal',
      () {
    final start =
        initial.map((c) => c['y'] == 405 ? {...c, 'face': 1} : c).toList();
    engine.evaluate(view(start, []));
    final after = view([card(135, 405, 4), ...anchors], []);
    final saved = engine.read(log);
    for (final bad in [
      {...after, 'rules': 'gold'},
      {...after, 'rules': 'color'},
      {
        ...after,
        'spent': ['undo']
      },
      {...after, 'pendingShuffle': true},
      {
        ...after,
        'tray': [4]
      },
      {
        ...after,
        'cards': [card(135, 405, 4), card(720, 180, 8), ...anchors]
      },
    ]) {
      expect(engine.evaluate(bad)['outOfSync'], true);
      expect(engine.read(log), saved);
    }
    final result = engine.evaluate(after);
    expect(result['recovered'], 3);
    expect(result['cleared'], 3);
    expect(engine.evaluate(after)['recovered'], 0);
  });

  test(
      'stationary twins stay pending until a later observation distinguishes the layer',
      () {
    final twins = [card(135, 405, 1), card(315, 405, 1), ...anchors];
    engine.cloudMaps = {
      'date': '2026-12-28',
      'daily': {
        'mode': 'ordinary',
        'colors': [],
        'layout': [
          for (final c in twins) [c['x'] * 8 / 90, c['y'] * 8 / 90, false, []],
          for (var i = 0; i < 2; i++)
            [
              twins[i]['x'] * 8 / 90,
              twins[i]['y'] * 8 / 90,
              false,
              [i]
            ],
        ]
      },
      'world': {'layout': []}
    };
    expect(engine.evaluate(view(twins, []))['cloudMap']['kind'], 'daily');
    final saved = engine.read(log);
    final after = view(twins.sublist(1), [1, 1]);
    expect(
        engine.evaluate({
          ...after,
          'repeatTray': [1]
        })['outOfSync'],
        true);
    for (int i = 0; i < 3; i++) {
      final retry = engine.evaluate(view(twins, [1]));
      expect(retry['awaitingMove'], true);
      expect(retry['comparison']['candidates'], hasLength(2));
      expect(retry['steps'], 0);
      expect(retry['index'], isNull);
      expect(engine.read(log), saved);
    }
    final result = engine.evaluate(after);
    expect(result['recovered'], 2);
    expect(result['steps'], 2);
    expect(jsonDecode(engine.read(log))['steps'], 2);
    engine.close();
    final resumed = engine.evaluate(after);
    expect(resumed['steps'], 2);
    expect(resumed['scores'], result['scores']);
    expect(
        engine.evaluate(view(twins.sublist(2), [1, 1, 1]))['outOfSync'], true);
    final triple = engine.evaluate(view(twins.sublist(2), []));
    // The other stack must still have two layers.
    expect(triple['outOfSync'], true);
    expect(triple['verifiedSteps'], 2);
  });

  test('three identical tops without a map never justify a guess', () {
    final cards = [
      for (final c in initial.take(3)) {...c, 'face': 1},
      ...anchors
    ];
    engine.evaluate(view(cards, [2, 3, 4, 5]));
    final retry = engine.evaluate(view(cards, [2, 3, 4, 5, 1]));
    expect(retry['awaitingMove'], true);
    final comparison = retry['comparison'];
    expect(comparison['candidates'], hasLength(3));
    expect(comparison['beforeTray'], [2, 3, 4, 5]);
    expect(comparison['afterTray'], [2, 3, 4, 5, 1]);
    expect(comparison['before'], hasLength(cards.length));
    expect(
        engine
            .evaluate(view(cards.sublist(1), [2, 3, 4, 5, 1, 1]))['outOfSync'],
        true);
    // Even without a map, later replacements can prove the two picked
    // sites. No undo order is inferred for the group.
    engine.evaluate(view(cards, [2, 3, 4, 5, 1]));
    final after = engine.evaluate(view([
      {...cards.first, 'face': 7},
      {...cards[1], 'face': 8},
      ...cards.skip(2)
    ], [
      2,
      3,
      4,
      5,
      1,
      1
    ]));
    expect(after['steps'], 2);
    expect(after['recovered'], 2);
    expect(after['comparison'], isNull);
  });

  test('two layers at one confirmed site can complete a triple', () {
    final cards = [
      card(135, 405, 1),
      card(315, 405, 1),
      card(495, 405, 1),
      ...anchors,
      card(675, 405, 8)
    ];
    engine.cloudMaps = {
      'date': '2026-12-28',
      'daily': {
        'mode': 'ordinary',
        'colors': [],
        'layout': [
          for (final c in cards) [c['x'] * 8 / 90, c['y'] * 8 / 90, false, []],
          for (final i in [1, 2, 8])
            [
              cards[i]['x'] * 8 / 90,
              cards[i]['y'] * 8 / 90,
              false,
              [i]
            ]
        ]
      },
      'world': {'layout': []}
    };
    engine.evaluate(view(cards, []));
    final single = engine.evaluate(view(cards.sublist(1), [1]));
    expect(single['steps'], 1);
    expect(single['comparison'], isNull);
    final pair = engine.evaluate(view(cards.sublist(1), [1, 1]));
    expect(pair['awaitingMove'], true);
    final cleared = view(cards.sublist(2), []);
    final result = engine.evaluate(cleared);
    expect(result['steps'], 3);
    expect(result['recovered'], 2);
    expect(result['cleared'], 3);
    engine.close();
    final replay = engine.evaluate(cleared);
    expect(replay['steps'], 3);
    expect(replay['cleared'], 3);
    expect(replay['scores'], result['scores']);
  });

  test('a later replacement cannot reverse the observed tray order', () {
    final cards = [
      card(135, 405, 1),
      card(315, 405, 1),
      card(495, 405, 2),
      ...anchors
    ];
    engine.evaluate(view(cards, []));
    final saved = engine.read(log);
    expect(engine.evaluate(view(cards, [1]))['awaitingMove'], true);
    final now = [
      {...cards.first, 'face': 4},
      cards[1],
      ...anchors
    ];
    for (int i = 0; i < 3; i++) {
      expect(engine.evaluate(view(now, [2, 1]))['outOfSync'], true);
    }
    expect(engine.read(log), saved);
    expect(engine.evaluate(view(now, [1, 2]))['recovered'], 2);
  });
}
