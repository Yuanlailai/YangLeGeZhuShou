import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter_test/flutter_test.dart';
import 'package:tile_snapshot/diagnostic.dart';
import 'package:tile_snapshot/failure.dart';
import 'package:tile_snapshot/game_hints.dart';
import 'package:tile_snapshot/main.dart';
import 'package:tile_snapshot/round.dart';

Board scene(
        {String error = 'slot',
        String theme = '',
        bool private = false,
        int time = 1}) =>
    Board({
      'w': 400,
      'h': 800,
      'trayY': 600,
      'trayWidth': 350,
      'failedSlot': 4,
      'reason': 'rim',
      'filled': 3,
      'error': error,
      'theme': theme,
      'offBoard': private,
      'cards': [],
      'hand': []
    }, client: 17, capturedAt: time);

void main() {
  for (final repeat in [true, false]) {
    testWidgets(
        'pick comparison freezes both trays and highlighted sites, repeat=$repeat',
        (t) async {
      final sample = Uint8List(768);
      for (int i = 0; i < sample.length; i += 3) {
        sample.setRange(i, i + 3, [33, 67, 180]);
      }
      final tiles = [
        [180, 360, 1, 'board'],
        [450, 540, 1, 'board']
      ];
      final comparison = {
        'pitch': 90,
        'before': tiles,
        'after': repeat ? tiles : tiles.sublist(1),
        'beforeTray': [1],
        'afterTray': [1, 1],
        'lost': repeat ? [] : [tiles.first],
        'revealed': [],
        'candidates': repeat ? tiles : [],
        'samples': sample,
        'reason': repeat ? 'repeat' : 'board'
      };
      final board = Board({
        'w': 900,
        'h': 1600,
        'trayY': 1315,
        'error': '',
        'cards': [
          [450, 540, 90, 1, 0]
        ],
        'hand': [1, 1]
      })
        ..apply({
          'comparison': comparison,
          'outOfSync': true,
          'awaitingMove': repeat
        });
      final issue = repeat
          ? FrameIssue.describe('move', board)
          : FrameIssue.fromAdvice(board)!;
      final report = Diagnostic(issue.withPixels(board, null), {}, 1);
      expect(report.facts, contains(repeat ? '2 处同图案' : '1 处原牌消失'));
      tiles.clear();
      board.advice.clear();
      sample.fillRange(0, sample.length, 0);
      await t.runAsync(() async {
        final codec = await ui.instantiateImageCodec(await report.encode());
        final image = (await codec.getNextFrame()).image;
        final data = (await image.toByteData())!;
        int blue = 0, highlight = 0;
        for (int i = 0; i < data.lengthInBytes; i += 4) {
          final color = data.getUint32(i);
          if (color == 0x2143b4ff) blue++;
          if (color == (repeat ? 0xffd472ff : 0xff967dff)) highlight++;
        }
        expect(blue, greaterThan(4000));
        expect(highlight, greaterThan(100));
        image.dispose();
        codec.dispose();
      });
    });
  }

  testWidgets(
      'diagnostic appends text below the exact failure and freezes counters',
      (t) async {
    final board = scene();
    final pixels = Uint8List(400 * 800 * 4)..fillRange(0, 400 * 800 * 4, 255);
    pixels[0] = 5;
    pixels[pixels.length - 4] = 27;
    final stats = {
      'verifiedSteps': 127,
      'cloudMap': {'kind': 'daily'}
    };
    final report = Diagnostic(
        FrameIssue.describe('slot', board).withPixels(board, pixels),
        stats,
        13);
    stats['verifiedSteps'] = 128;
    expect(report.facts, contains('127'));
    expect(report.facts, contains('每日挑战'));
    expect(report.banner['slot'], [200, 625, 50]);
    await t.runAsync(() async {
      final codec = await ui.instantiateImageCodec(await report.encode());
      final image = (await codec.getNextFrame()).image;
      expect(image.width, 400);
      expect(image.height, greaterThan(800));
      final bytes = (await image.toByteData())!;
      expect(bytes.getUint8(0), 5);
      expect(bytes.getUint8(pixels.length - 4), 27);
      expect(bytes.getUint8(400 * 600 * 4), 255);
      image.dispose();
      codec.dispose();
    });
  });

  testWidgets('blank and unconfirmed theme screens only export text',
      (t) async {
    for (final b in [
      scene(private: true, theme: 'faces', error: 'board'),
      scene(error: 'blank')
    ]) {
      final issue = FrameIssue.describe(b.error, b)
          .withPixels(b, Uint8List(400 * 800 * 4));
      expect(issue.frame, isNull);
      expect(issue.code, b.error == 'blank' ? 'C02' : 'T01');
      final report = Diagnostic(issue, {}, null);
      expect(report.banner['slot'], isNull);
      await t.runAsync(() async {
        final codec = await ui.instantiateImageCodec(await report.encode());
        final image = (await codec.getNextFrame()).image;
        expect(image.width, 900);
        expect(image.height, lessThan(800));
        image.dispose();
        codec.dispose();
      });
    }
  });

  testWidgets(
      'warning overlay renews, leaves slot interior visible, clears on blur',
      (t) async {
    final b = scene();
    final report = Diagnostic(
        FrameIssue.describe('slot', b).withPixels(b, null), {}, null);
    final calls = <String>[];
    final hints = GameHints(send: (frame, pixels) {
      calls.add(frame == null
          ? 'clear'
          : pixels == null
              ? 'renew'
              : 'draw');
      if (pixels != null) {
        int alpha(int x, int y) => pixels[4 * (y * 400 + x) + 3];
        expect(alpha(200, 625), 0);
        expect(alpha(200, 20), greaterThan(0));
        expect(alpha(200, 400), 0);
        expect(
            [for (int i = 180; i < 220; i++) alpha(i, 600)].any((a) => a != 0),
            isTrue);
      }
      return 1;
    });
    await t.runAsync(() async {
      await hints.showFailure(b, report);
      await hints.showFailure(scene(time: 2), report);
      await hints.showFailure(scene(time: 0), report);
    });
    expect(calls, ['draw', 'renew', 'clear']);
  });

  testWidgets(
      'private theme hint settles, provides no raw export, clears on leaving',
      (t) async {
    var theme = 'faces';
    await t.pumpWidget(TileApp(
        grab: (_, __) async => (
              board:
                  scene(private: true, time: 0, error: 'board', theme: theme),
              pixels: null
            )));
    await t.tap(find.text('启动提示'));
    await t.pump();
    expect(find.text('保存诊断图'), findsNothing);
    for (int i = 0; i < 3; i++) await t.pump(const Duration(milliseconds: 365));
    expect(find.textContaining('疑似使用了非经典主题'), findsOneWidget);
    expect(find.text('保存诊断图'), findsOneWidget);
    expect(find.text('保存异常截图'), findsNothing);
    theme = '';
    await t.pump(const Duration(milliseconds: 365));
    expect(find.text('保存诊断图'), findsNothing);
    await t.tap(find.text('停止提示'));
    await t.pump();
  });
}
