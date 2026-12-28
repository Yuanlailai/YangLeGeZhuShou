import 'dart:io';
import 'package:flutter/services.dart';
import 'dart:ui' as ui;
import 'round.dart';
import 'engine.dart';
import 'live_timing.dart';

const images = MethodChannel('dev.huangrass.tiles/images');

/// Only the problematic sample is kept. Never fall back to a later screen grab.
class FrameIssue {
  FrameIssue(this.title, this.detail,
      {this.code = 'R00', this.action = '', this.sample, this.timing});
  final String title, detail, code, action;
  final ScanResult? sample;
  final LiveTiming? timing;
  FrameIssue withTiming(LiveTiming value) => FrameIssue(title, detail,
      code: code, action: action, sample: sample, timing: value);
  ScanResult? get frame => sample?.pixels == null ? null : sample;
  static const _waitNote = '已保留上次确认的进度。请暂停取牌，等助手自动核对。若仍未恢复，建议在游戏中重开一局。';
  static const _waitAction = '先等自动核对，仍未恢复请在游戏中重开';

  static bool awaitingPick(Board b) =>
      b.advice['awaitingMove'] == true && b.advice['outOfSync'] == true;

  static FrameIssue? fromAdvice(Board b) {
    final a = b.advice;
    if (a['intro'] == true || a['awaitingMove'] == true) return null;
    if (a['outOfSync'] == true) {
      final count = a['missing'];
      final prior = a['previousTrayCount'];
      return FrameIssue(
          '第 ${a["verifiedSteps"] ?? 0} 步后未能确认取牌',
          [
            if (a['awaitingColor'] == true)
              '变色牌的图案尚未稳定。'
            else if (count is int && count > 0)
              '有 $count 张明牌不在原位。'
            else
              '当前牌面与上一步对不上。',
            if (prior is int) '底槽 $prior → ${b.hand.length} 张。',
            _waitNote,
          ].join(),
          code: 'P01',
          action: a['awaitingColor'] == true ? '请等变色动画结束' : _waitAction);
    }
    final warnings = [
      for (final k in ['issue', 'storageWarning', 'checkpointWarning'])
        if (a[k] is String && (a[k] as String).isNotEmpty) a[k] as String
    ];
    if (warnings.isNotEmpty)
      return FrameIssue('本局记录异常', warnings.join('。'),
          code: 'P02', action: warnings.first);
    return null;
  }

  factory FrameIssue.describe(String code, Board? b) {
    final size = b == null ? '' : '${b.width} × ${b.height}，';
    if (b != null && b.theme.isNotEmpty && b.error == code) {
      final part = switch (b.theme) {
        'floor' => '多个底槽空格的颜色',
        'faces' => '多张牌的底色',
        _ => '底槽边框颜色'
      };
      return FrameIssue('疑似使用了非经典主题', '$part与已支持的样式不符。请切回「经典主题」，无需清除本地图案。',
          code: 'T01', action: '$part不符，请切回「经典主题」');
    }
    final reason = switch (b?.reason) {
      'rim' => '牌的边框不完整',
      'gap' => '前面有空格，这一格却检测到牌',
      'icon' => '图案无法匹配',
      'triple' => '同一图案出现三次，可能还没消除',
      _ => '无法确定这一格的图案',
    };
    return switch (code) {
      'slot' => FrameIssue(
          b != null && b.failedSlot > 0
              ? '底槽第 ${b.failedSlot} 格识别失败'
              : '底槽识别失败',
          '$reason。已认出 ${b?.filled ?? 0} 张底槽牌。',
          code: 'R04',
          action: switch (b?.reason) {
            'rim' => '边框不完整，请移开遮挡底槽的悬浮窗',
            'gap' => '前方有空格，请检查底槽是否被遮挡',
            'triple' => '同图案出现三次，请等消除结束',
            _ => '图案无法确认，请检查底槽是否被遮挡'
          }),
      'size' => FrameIssue('画面尺寸不合适', '${size}请保持竖屏并完整显示游戏。',
          code: 'R01', action: '请竖屏完整显示游戏'),
      'tray' => FrameIssue('没找到底槽', '${size}请检查游戏下方是否被遮挡或裁切。',
          code: 'R02', action: '检查下方遮挡或裁切，换过主题请切回经典'),
      'board' => FrameIssue('明牌数量异常', '${size}检测到 ${b?.found ?? 0} 张明牌，暂时无法评分。',
          code: 'R03', action: '检测到 ${b?.found ?? 0} 张，请检查遮挡和主题'),
      'motion' when b?.valid == true => FrameIssue(
          '等待变色结束', '变色牌上的图案疑似仍在缩放，暂不录入。',
          code: 'R05', action: '请等图案稳定后再取牌'),
      'motion' => FrameIssue('牌面一直未稳定', '牌块边缘有重叠或位置正在变化，暂时无法评分。',
          code: 'R05', action: '请先停止取牌，等动画结束'),
      'unknown' => FrameIssue('明牌图案无法确认', '已认出 ${b?.found ?? 0} 张明牌，另有图案无法匹配。',
          code: 'R06', action: '已识别 ${b?.found ?? 0} 张，请检查遮挡或变色动画'),
      'patterns' => FrameIssue('图案与本地图库不匹配', '只有换过整套图案才需重新学习。换过主题请先切回「经典主题」。',
          code: 'R07', action: '请检查图案包，换过主题请先切回经典'),
      'planner' => FrameIssue('评分计算失败', '本次没有得到选牌结果，请稍后重试。',
          code: 'P03', action: '未得到选牌结果，请稍后重试'),
      'overlay' => FrameIssue('无法显示悬浮提示', '已识别牌面，但标记未能显示在游戏上。',
          code: 'H01', action: '请检查悬浮窗权限'),
      'timeout' => FrameIssue('提示更新超时', '等待提示更新已满 10 秒，请暂停后继续识别。',
          code: 'P05', action: '请暂停后继续识别'),
      'grab' => FrameIssue('游戏窗口没有返回画面', '请检查窗口是否被最小化或停止响应。', code: 'C01'),
      'blank' => FrameIssue('采集画面为空', '游戏窗口返回了黑屏或白屏。',
          code: 'C02', action: '请检查游戏窗口是否正常显示'),
      'projection' => FrameIssue(
          '共享画面为空', '若能看到游戏，请在设置中搜索「屏幕共享保护」，检查微信或抖音是否受保护，并确认共享整个屏幕。',
          code: 'C02', action: '若游戏可见，请检查「屏幕共享保护」和共享范围'),
      'noFrame' => FrameIssue('尚未收到共享画面', '请停止共享，再重新授权共享整个屏幕。',
          code: 'C01', action: '请重新授权共享整个屏幕'),
      'move' => FrameIssue(
          '还不能确定取走了哪张牌',
          [
            if (b?.advice['previousTrayCount'] case final int prior)
              '底槽 $prior → ${b!.hand.length} 张。',
            _waitNote
          ].join(),
          code: 'P04',
          action: _waitAction),
      _ => FrameIssue('牌面识别失败', '识别模块未返回有效结果，请检查程序文件。', action: '请重新启动助手'),
    };
  }

  FrameIssue withPixels(Board board, Uint8List? pixels, {LiveTiming? timing}) {
    if (board.offBoard ||
        board.error == 'blank' ||
        pixels == null ||
        pixels.isEmpty ||
        pixels.length != board.width * board.height * 4) pixels = null;
    return FrameIssue(title, detail,
        code: code,
        action: action,
        sample: (board: board, pixels: pixels),
        timing: timing ?? this.timing);
  }
}

Future<Uint8List> encodeFailure(ScanResult frame) async {
  final image = await render(frame);
  try {
    final png = await image.toByteData(format: ui.ImageByteFormat.png);
    if (png == null) throw StateError('PNG');
    return png.buffer.asUint8List(png.offsetInBytes, png.lengthInBytes);
  } finally {
    image.dispose();
  }
}

Future<String?> saveFailure(ScanResult frame, {Directory? folder}) async {
  return savePng(await encodeFailure(frame), folder: folder);
}

Future<String?> savePng(Uint8List png, {Directory? folder}) async {
  final name = 'tile-${DateTime.now().millisecondsSinceEpoch}.png';
  if (Platform.isAndroid && folder == null) {
    return images
        .invokeMethod<String>('saveImage', {'name': name, 'bytes': png});
  }
  final dir = folder ??
      Directory('${File(Platform.resolvedExecutable).parent.path}/screenshots');
  await dir.create(recursive: true);
  final file = File('${dir.path}/$name');
  await file.writeAsBytes(png, flush: true);
  return '工具目录下的 screenshots 文件夹';
}
