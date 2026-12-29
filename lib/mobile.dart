import 'dart:typed_data';

import 'hint_focus.dart';
import 'round.dart';
import 'session.dart';

// Coordinates in the policy are normalized around the tray. Check the
// unchanged, unscaled RGBA frame held for this specific failed observation.
// Both a shaded tile and the cream border of a missed face must fail.
List<int>? emptyMapReveal(Board b, Uint8List pixels) {
  if (!b.valid ||
      b.offBoard ||
      b.limited ||
      b.unlinkedCount != 0 ||
      b.playWidth <= 0 ||
      b.pitch < 16 ||
      pixels.length != b.width * b.height * 4 ||
      b.advice['outOfSync'] != true) return null;
  if (b.advice['checkReveal'] case [int x, int y]) {
    final scale = b.playWidth / 900;
    final cx = b.left + (x * scale).round();
    final cy = b.trayY + ((y - 1315) * scale).round();
    final radius = (b.pitch * .34).round();
    if (cx - radius < b.left ||
        cx + radius >= b.left + b.playWidth ||
        cx - radius < 0 ||
        cx + radius >= b.width ||
        cy - radius < 0 ||
        cy + radius >= b.trayY ||
        cy + radius >= b.height) {
      return null;
    }
    for (var j = cy - radius; j <= cy + radius; j++) {
      for (var i = cx - radius; i <= cx + radius; i++) {
        final k = (j * b.width + i) * 4;
        if ((pixels[k] - 195).abs() > 16 ||
            pixels[k + 1] < 239 ||
            (pixels[k + 2] - 139).abs() > 16) return null;
      }
    }
    return [x, y];
  }
  return null;
}

// Watch every playable tile, including unranked ones. A tap can reveal an
// identical face in the same position, so always include the whole tray.
List<List<int>> mobileWatchAreas(Board b) {
  if (!b.valid ||
      b.trayY <= 0 ||
      b.playWidth <= 0 ||
      b.tiles.any((t) => t.size <= 0)) {
    return [];
  }
  final areas = <List<int>>[];
  for (final t in b.tiles) {
    // Watch the face itself. Wandering sheep can brush the outside of a
    // tile or pass immediately above the tray without changing the board.
    final r = (t.size * .43).ceil();
    areas.add([t.x - r, t.y - r, t.x + r, t.y + r]);
  }
  areas.add([
    b.left,
    b.trayY,
    b.left + b.playWidth,
    b.trayY + (b.playWidth * .17).ceil(),
  ]);
  final focus = HintFocus.from(b);
  if (focus != null && focus.tool) {
    areas.add([
      (focus.x - focus.width / 2).floor(),
      (focus.y - focus.height / 2).floor(),
      (focus.x + focus.width / 2).ceil(),
      (focus.y + focus.height / 2).ceil(),
    ]);
  }
  return areas;
}

// Only geometry and short labels go back to the Android overlay.
Map<String, dynamic> mobileHints(Board b, int limit) {
  if (!b.valid || b.advice.isEmpty || b.advice['intro'] == true) return {};
  final info = b.advice;
  // Leave the entire stack visible and monitored while it slides.
  if (info['awaitingMove'] == true) {
    return {
      'settling': true,
      if (info['outOfSync'] != true) 'payout': true,
    };
  }
  final marks = <List<Object>>[];
  String tip = '';
  if (info['outOfSync'] == true) {
    tip = info['awaitingColor'] == true ? '等待变色结束' : '等待自动核对本局进度';
  } else {
    final item = info['item'];
    if (item != null) {
      tip = item == 'revive' ? '请确认能否复活' : '建议使用${items[item] ?? '道具'}';
      final f = HintFocus.from(b);
      if (f != null && f.tool) {
        marks.add([f.x, f.y, f.unit, '', 'tool', f.width, f.height]);
      }
    } else {
      if (info['scoreMode'] == 'revive') {
        tip = '这一步可能需要复活';
      } else if (info['risk'] is String) {
        tip = info['risk'];
      }
      final ranked = b.ranked(limit);
      final steps = b.numbered;
      // The first stepCount entries are always in click order. Additional
      // score labels never change the numbers or hide a later pick.
      for (final i in {...steps, ...ranked}) {
        final tile = b.tiles[i];
        final showScore = steps.isEmpty || (limit != 1 && ranked.contains(i));
        final label = showScore ? b.scoreLabel(i, compact: limit == 1) : '';
        marks.add([
          tile.x,
          tile.y,
          tile.size,
          label,
          marks.isEmpty ? 'first' : 'score'
        ]);
      }
      if (marks.isEmpty && tip.isEmpty) tip = '暂无安全选择，请检查底槽';
    }
  }
  return {
    'marks': marks,
    // Only the planner's confirmed first pick may trigger input. A re-scan
    // with a new frame ID but the same verified step is still the same move.
    if (marks.isNotEmpty &&
        marks.first[4] == 'first' &&
        info['verifiedSteps'] is int &&
        !b.offBoard &&
        info['outOfSync'] != true &&
        info['awaitingColor'] != true &&
        info['scoreMode'] != 'probe' &&
        info['scoreMode'] != 'revive' &&
        tip.isEmpty)
      'tapStep': info['verifiedSteps'],
    if (b.numbered.isNotEmpty) 'stepCount': b.numbered.length,
    'tip': tip,
    'y': b.trayY - b.playWidth * .072,
  };
}
