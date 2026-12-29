import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:tile_snapshot/mobile.dart';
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

  test('P01 verifies empty grass before leaving a conflicting daily map', () {
    final play = Play(engine);
    const tray = [1, 1, 2, 3];
    final opening = [
      for (final (i, face) in tray.indexed) card(135 + 135 * i, 270, face),
      card(450, 585, 4),
      card(720, 585, 4),
      ...anchors
    ];
    engine.cloudMaps = {
      'date': '2026-12-29',
      'daily': {
        'mode': 'ordinary',
        'colors': [],
        'layout': [
          for (final c in opening)
            [c['x'] * 8 / 90, c['y'] * 8 / 90, false, []],
          [
            44,
            48,
            false,
            [4]
          ]
        ]
      },
      'world': {'layout': []}
    };
    for (var i = 0; i <= 4; i++) {
      final r =
          play.analyze(frame(opening.sublist(i), tray.take(i).toList()), {});
      expect(r['verifiedSteps'], i);
      expect(r['cloudMap']['kind'], 'daily');
    }
    final checkpoint = engine.read(log);
    final rest = opening.sublist(5);
    final next = frame(rest, [...tray, 4]);
    next.apply(play.analyze(next, {}));
    expect(next.advice['outOfSync'], isTrue);
    expect(next.advice['checkReveal'], [495, 540]);
    expect(next.advice['comparison']['reason'], 'mapReveal');
    final pixels = Uint8List(next.width * next.height * 4);
    expect(emptyMapReveal(next, pixels), isNull);
    for (int y = 505; y <= 575; y++) {
      for (int x = 460; x <= 530; x++) {
        final k = (y * next.width + x) * 4;
        pixels.setAll(k, [195, 254, 139, 255]);
      }
    }
    final proof = emptyMapReveal(next, pixels);
    expect(proof, [495, 540]);
    pixels[(540 * next.width + 495) * 4] = 245;
    expect(emptyMapReveal(next, pixels), isNull);
    expect(
        play.analyze(next, {
          'emptyReveal': [450, 585]
        })['outOfSync'],
        true);
    final opts = {'emptyReveal': proof};
    for (final bad in [
      frame(rest, [...tray, 5]),
      frame(rest.sublist(1), [...tray, 4]),
      frame([card(730, 585, 4), ...anchors], [...tray, 4]),
    ]) {
      expect(play.analyze(bad, opts)['outOfSync'], true);
    }
    expect(engine.read(log), checkpoint);
    final verified = play.analyze(next, opts);
    expect(verified['verifiedSteps'], 5);
    expect(verified['cloudMap'], isNull);
    expect(verified['complete'], false);
    expect(verified['outOfSync'], isNot(true));
    expect(play.analyze(next, {})['verifiedSteps'], 5);
    engine.close();
    final resumed = Play(engine);
    final result = resumed.analyze(next, {});
    expect(result['restoredItems'], isNotNull);
    expect(result['verifiedSteps'], 5);
    expect(result['inventory'], verified['inventory']);
    expect(
        resumed.analyze(frame(anchors, [...tray, 4, 4]), {})['verifiedSteps'],
        6);
  });

  group('shuffle', () {
    // P01: eight of nine board tops change. The two reserve cards and
    // the five tray cards, including the pair, stay exactly where they were.
    const tray = [1, 2, 3, 3, 4], reserve = [5, 6];
    final before = [
      card(720, 450, 7),
      card(180, 675, 6),
      card(720, 675, 8),
      card(450, 720, 9),
      card(720, 765, 9),
      card(720, 855, 1),
      card(450, 900, 2),
      card(720, 945, 5),
      card(405, 990, 7),
    ];
    final after = [
      for (final (i, face) in [8, 7, 8, 7, 6, 7, 1, 1, 10].indexed)
        {...before[i], 'face': face}
    ];

    for (final button in [1, 0, -1]) {
      test('unchanged button $button, reserve and tray', () {
        final play = Play(engine);
        final first = frame(before, tray, reserve: reserve)
          ..buttons[2] = button;
        play.analyze(first, {});
        final next = frame(after.reversed.toList(), tray, reserve: reserve)
          ..buttons[2] = button;
        final result = play.analyze(next, {});
        expect(result['outOfSync'], isNot(true));
        expect(result['usedItem'], 'shuffle');
        expect(result['inventory']['shuffle'], false);
        expect(result['verifiedSteps'], 0);
        expect(result['recovered'], 0);
        expect(play.analyze(next, {})['usedItem'], isNull);
        expect(play.analyze(first, {})['outOfSync'], true);
      });
    }

    test('missing sites, motion, reserve changes and small edits stay pending',
        () {
      final play = Play(engine);
      final first = frame(before, tray, reserve: reserve)..buttons[2] = -1;
      play.analyze(first, {});
      final prior = play.previous;
      for (final invalid in [
        frame(after.sublist(1), tray, reserve: reserve),
        frame([
          {...after.first, 'x': 540},
          ...after.skip(1)
        ], tray, reserve: reserve),
        frame(after, tray, reserve: [6, 5]),
        frame(after, [1, 2, 3, 3, 5], reserve: reserve),
        frame([...after.take(4), ...before.skip(4)], tray, reserve: reserve),
      ]) {
        invalid.buttons[2] = -1;
        final r = play.analyze(invalid, {});
        expect(r['outOfSync'], true);
        expect(r['inventory']['shuffle'], true);
        expect(play.previous, same(prior));
      }
      // Seven of nine board faces changed. The unchanged reserve must not
      // dilute the evidence on the board itself.
      final valid =
          frame([...after.take(8), before.last], tray, reserve: reserve);
      expect(play.analyze(valid, {})['usedItem'], 'shuffle');
    });

    test('a gray button can confirm a small swap after an unchanged frame', () {
      final play = Play(engine);
      play.analyze(frame(before, tray), {});
      final dim = frame(before, tray)..buttons[2] = 0;
      expect(play.analyze(dim, {})['inventory']['shuffle'], true);
      final swap = frame([
        {...before.first, 'face': 6},
        {...before[1], 'face': 7},
        ...before.skip(2)
      ], tray)
        ..buttons[2] = 0;
      expect(play.analyze(swap, {})['usedItem'], 'shuffle');
    });

    test('early dimming, map, checkpoint and the next pick', () {
      final play = Play(engine);
      const picks = [5, 6, 4, 1, 2, 3, 3];
      final opening = [
        for (final (i, face) in picks.indexed) card(135 + 90 * i, 270, face),
        ...before
      ];
      engine.cloudMaps = {
        'date': '2026-12-28',
        'daily': {'layout': []},
        'world': {
          'mode': 'ordinary',
          'colors': [],
          'layout': [
            for (final c in opening)
              [c['x'] * 8 / 90, c['y'] * 8 / 90, false, []],
            for (final i in [8, 9])
              [
                opening[i]['x'] * 8 / 90,
                opening[i]['y'] * 8 / 90,
                false,
                [i]
              ]
          ]
        }
      };
      for (int i = 0; i <= 6; i++) {
        final r =
            play.analyze(frame(opening.sublist(i), picks.take(i).toList()), {});
        expect(r['verifiedSteps'], i);
        expect(r['cloudMap']['kind'], 'world');
      }
      for (int i = 6; i <= 7; i++) {
        play.analyze(
            frame(opening.sublist(i), picks.sublist(3, i),
                reserve: picks.sublist(0, 3), move: 0),
            {});
      }
      final old = frame(before, tray, reserve: reserve, move: 0);
      final verified = play.analyze(old, {});
      expect(verified['verifiedSteps'], 8);
      old.buttons[2] = 0;
      expect(play.analyze(old, {})['usedItem'], isNull);
      final shuffled = frame(after, tray, reserve: reserve, move: 0)
        ..buttons[2] = 0;
      final result = play.analyze(shuffled, {});
      expect(result['usedItem'], 'shuffle');
      expect(result['verifiedSteps'], 8);
      expect(result['inventory'], {...verified['inventory'], 'shuffle': false});
      expect(result['cloudMap']['kind'], 'world');
      engine.close();
      final resumed = Play(engine);
      final restored = resumed.analyze(shuffled, {});
      expect(restored['verifiedSteps'], 8);
      expect(restored['inventory'], result['inventory']);
      expect(restored['usedItem'], isNull);
      final next =
          frame(after.sublist(1), [...tray, 8], reserve: reserve, move: 0)
            ..buttons[2] = 0;
      expect(resumed.analyze(next, {})['verifiedSteps'], 9);
    });
  });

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

  test('a stationary two-tile mapped stack can look flat across a triple', () {
    // Only one edge is visible. Both raw scans report an ordinary face, but
    // projecting the first one onto the map makes the top a blind stack.
    final milk = card(675, 540, 5);
    final fixed = [...anchors, card(405, 540, 4)];
    final opening = [
      for (var i = 0; i < 3; i++) card(135 + i * 180, 270, 7),
      card(675, 270, 8),
      ...fixed,
      milk
    ];
    engine.cloudMaps = {
      'date': '2026-12-29',
      'daily': {'layout': []},
      'world': {
        'mode': 'ordinary',
        'colors': [],
        'layout': [
          for (final c in opening)
            [c['x'] * 8 / 90, c['y'] * 8 / 90, identical(c, milk), []],
          [
            61,
            48,
            true,
            [opening.length - 1]
          ]
        ]
      }
    };
    expect(engine.evaluate(view(opening, []))['matched'], true);
    expect(engine.evaluate(view(opening.sublist(1), [7]))['steps'], 1);
    final saved = engine.read(log);
    final after = view([...fixed, milk], [8]);
    for (final bad in [
      view([...fixed, card(686, 540, 5)], [8]),
      view([...fixed, card(675, 540, 6)], [8]),
      view([...fixed, milk], [7]),
    ]) {
      expect(engine.evaluate(bad)['outOfSync'], true);
      expect(engine.read(log), saved);
    }
    final result = engine.evaluate(after);
    expect(result['recovered'], 3);
    expect(result['steps'], 4);
    expect(result['matched'], true);
    engine.close();
    expect(engine.evaluate(after)['steps'], 4);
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
