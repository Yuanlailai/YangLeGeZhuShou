import 'dart:io';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/painting.dart';
import 'package:flutter/services.dart';
import 'engine.dart';
import 'failure.dart';
import 'live_timing.dart';
import 'pattern_preview.dart' show PatternPainter;
import 'patterns.dart' show patternBytes, patternCapacity;
import 'updates.dart' show appName, appVersion;

part 'pick_comparison.dart';

// Freeze the counters with the failing sample. Never consult a later board,
// grab a replacement image, or include exception strings or window handles.
class Diagnostic {
  Diagnostic(this.issue, Map<String, dynamic> stats, int? patterns,
      {String? system, String? resolution})
      : time = DateTime.now(),
        _timing = issue.timing,
        system = system ?? (Platform.isAndroid ? 'Android' : 'Windows'),
        resolution = issue.sample == null
            ? resolution
            : '${issue.sample!.board.width}×${issue.sample!.board.height}' {
    final b = issue.sample?.board;
    if (b != null &&
        b.valid &&
        !b.offBoard &&
        (issue.code == 'P01' || issue.code == 'P04')) {
      _comparison = _PickComparison.read(b.advice['comparison']);
    }
    final cloud = stats['cloudMap'];
    final steps = stats['verifiedSteps'];
    final count = patterns ?? stats['patterns'];
    final geometry = [
      if (b != null &&
          !b.offBoard &&
          b.error != 'blank' &&
          !(b.error == 'scan' &&
              (issue.code == 'P05' || issue.code == 'H01'))) ...[
        if (b.trayY > 0) '底槽 Y=${b.trayY} · 宽 ${b.trayWidth}' else '未定位底槽',
        if (b.valid)
          '底槽 ${b.hand.length} / 7 · 明牌 ${b.tiles.length}'
        else if (b.trayY > 0)
          '底槽已读 ${b.filled} / 7',
        if (b.failedSlot > 0)
          '第 ${b.failedSlot} 格 · ${b.reason}'
        else if (b.error.isNotEmpty)
          '识别阶段 ${b.error}',
      ],
      if (b != null && b.theme.isNotEmpty) '样式 ${b.theme}',
    ];
    final progress = [
      if (steps is int) '上次确认第 $steps 步',
      if (count is int) '本地图案 $count / $patternCapacity',
      if (cloud is Map)
        '上次匹配${cloud["kind"] == "daily" ? "每日挑战" : "大世界"}'
      else if (steps is int)
        '未匹配云地图',
    ];
    _facts = [geometry, progress]
        .where((group) => group.isNotEmpty)
        .map((group) => group.join('  ·  '))
        .join('\n');
  }
  final FrameIssue issue;
  final DateTime time;
  final String system;
  final String? resolution;
  late final String _facts;
  _PickComparison? _comparison;
  LiveTiming? _timing;
  String get facts => [
        if (_facts.isNotEmpty) _facts,
        if (_comparison case final comparison?) comparison.summary,
        if (_timing != null) _timing!.text,
      ].join('\n');

  void recordDisplay(int id, Map timing) {
    if (_timing?.id != id ||
        _timing?.phase == 'done' ||
        issue.code == 'P05' ||
        issue.code == 'H01') return;
    _timing = _timing!.withDisplay(timing);
  }

  final elapsed = Stopwatch()..start();

  Map<String, dynamic> get banner {
    final b = issue.sample?.board;
    final label = [issue.code, appVersion, if (resolution != null) resolution!]
        .join(' · ');
    return {
      'heading': issue.title,
      'action': issue.action.isEmpty ? issue.detail : issue.action,
      'label': label,
      if (b != null &&
          issue.code == 'R04' &&
          b.failedSlot >= 1 &&
          b.failedSlot <= 7 &&
          b.trayWidth > 0 &&
          b.trayY > 0)
        'slot': [
          b.left +
              (b.playWidth - b.trayWidth) ~/ 2 +
              ((b.failedSlot - .5) * b.trayWidth / 7).floor(),
          b.trayY + b.trayWidth ~/ 14,
          b.trayWidth ~/ 7,
        ],
    };
  }

  Future<Uint8List> encode() async {
    final frame = issue.frame;
    final age = elapsed.elapsed.inSeconds;
    final original = frame == null ? null : await render(frame);
    try {
      final width = original?.width ?? 900;
      final offset = original?.height ?? 0;
      final recorder = ui.PictureRecorder();
      final canvas = Canvas(recorder);
      if (original != null) canvas.drawImage(original, Offset.zero, Paint());
      // Append the panel, never rescale or annotate the source pixels.
      final scale = width / 900;
      canvas.translate(0, offset.toDouble());
      canvas.scale(scale);
      final lines = <TextPainter>[];
      void line(String text, double size, Color color, {bool bold = false}) {
        if (text.isEmpty) return;
        lines.add(_text(text, size, color, bold: bold)..layout(maxWidth: 824));
      }

      line(
          '$appName  $appVersion    ·    $system${resolution == null ? "" : "    ·    $resolution"}',
          28,
          _mint);
      line('${issue.code}   ${issue.title}', 40, _amber, bold: true);
      line(issue.detail, 32, const Color(0xffffffff));
      if (issue.action.isNotEmpty &&
          issue.code.startsWith('R') &&
          !issue.detail.contains(issue.action)) {
        line(issue.action, 30, _amber);
      }
      line(_facts, 28, _mint);
      final comparison = _comparison;
      if (comparison != null) {
        line(comparison.summary, 28, _amber, bold: true);
      }
      final diagramAfter = lines.length;
      if (_timing case final timing?) {
        line(timing.summary, 28, const Color(0xffffffff), bold: true);
        line(timing.details, 28, _mint);
      }
      line(
          '${time.toString().split(".").first} 确认    ·    ${_timing == null ? "已观察" : "告警后观察"} $age 秒${frame == null ? "    ·    无可导出画面" : ""}',
          25,
          _mint);
      final height = (lines.fold<double>(56 + (comparison?.height ?? 0),
                  (sum, t) => sum + t.height + 15) *
              scale)
          .ceil();
      canvas.drawRect(
          Rect.fromLTWH(0, 0, 900, height / scale), Paint()..color = _dark);
      var y = 30.0;
      for (final (i, line) in lines.indexed) {
        line.paint(canvas, Offset(38, y));
        y += line.height + 15;
        line.dispose();
        if (i + 1 == diagramAfter && comparison != null) {
          comparison.paint(canvas, y);
          y += comparison.height;
        }
      }
      final picture = recorder.endRecording();
      try {
        final image = await picture.toImage(width, offset + height);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) throw StateError('PNG');
          return Uint8List.sublistView(data);
        } finally {
          image.dispose();
        }
      } finally {
        picture.dispose();
      }
    } finally {
      original?.dispose();
    }
  }
}

const _dark = Color(0xff102f2b),
    _amber = Color(0xffffd472),
    _mint = Color(0xffbce9d6);
TextPainter _text(String value, double size, Color color,
        {bool bold = false}) =>
    TextPainter(
        text: TextSpan(
            text: value,
            style: TextStyle(
                fontSize: size,
                color: color,
                height: 1.25,
                fontFamily: Platform.isWindows ? 'Microsoft YaHei UI' : null,
                fontWeight: bold ? FontWeight.bold : FontWeight.normal)),
        textDirection: TextDirection.ltr);

// Restrict the two text lines to the header above the native tile search.
void paintDiagnostic(Canvas canvas, Size size, Diagnostic report) {
  final data = report.banner;
  final w = size.width;
  final unit = math.min(w * .038, size.height * .032);
  final rect = Rect.fromLTWH(w * .025, unit * .12, w * .95, unit * 2.85);
  canvas.drawRRect(RRect.fromRectAndRadius(rect, Radius.circular(unit * .42)),
      Paint()..color = _dark);
  void label(
      String text, double x, double y, double font, double room, Color color,
      {bool bold = false}) {
    final p = _text(text, font, color, bold: bold)..layout();
    final k = math.min(1.0, room / p.width);
    canvas.save();
    canvas.translate(x, y - p.height * k / 2);
    canvas.scale(k);
    p.paint(canvas, Offset.zero);
    canvas.restore();
    p.dispose();
  }

  label(data['heading'], w * .05, unit * .89, unit, w * .55, _amber,
      bold: true);
  label(data['label'], w * .62, unit * .89, unit * .68, w * .33, _mint);
  label(data['action'], w * .05, unit * 2.16, unit * .9, w * .9,
      const Color(0xffffffff));
  final slot = data['slot'] as List<int>?;
  if (slot == null || slot[2] < 1) return;
  final d = slot[2].toDouble();
  final box = Rect.fromCenter(
      center: Offset(slot[0].toDouble(), slot[1].toDouble()),
      width: d * .98,
      height: d * .98);
  final paint = Paint()
    ..color = const Color(0xffff4747)
    ..style = PaintingStyle.stroke
    ..strokeWidth = d * .062;
  final path = Path()
    ..addRRect(RRect.fromRectAndRadius(box, Radius.circular(d * .14)));
  for (final metric in path.computeMetrics()) {
    for (double i = 0; i < metric.length; i += d * .25) {
      canvas.drawPath(metric.extractPath(i, i + d * .16), paint);
    }
  }
}
