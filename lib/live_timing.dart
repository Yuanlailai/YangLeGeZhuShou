// Worker messages carry elapsed milliseconds, never wall-clock timestamps.
// A null duration means that the worker has just entered the stage.
enum PlanStage { match, score }

typedef PlanProgress = void Function(PlanStage stage, int? duration);

// Timings belong to one Android projection revision. Flutter measures only
// its own work. The native timer spans the whole frame, including IPC.
class LiveTrace {
  LiveTrace(this.id, Map? native) : _native = native ?? const {};
  LiveTrace.rescore(this.id)
      : _native = const {},
        _active = 'queue';
  static LiveTiming fromWarning(int id, Map native) {
    final trace = LiveTrace(id, native).._active = null;
    return trace.snapshot(native);
  }

  final int id;
  final Map _native;
  final _watch = Stopwatch()..start();
  final _stages = <String, int>{};
  String? _active = 'decode';
  int _since = 0;

  void enter(String? next, {int? measured}) {
    final now = _watch.elapsedMilliseconds;
    final last = _active;
    if (last != null) {
      _stages[last] = (_stages[last] ?? 0) + (measured ?? now - _since);
    }
    _since = now;
    _active = next;
  }

  void planning(PlanStage stage, int? duration) {
    if (duration == null) {
      enter(stage.name);
    } else {
      enter(stage == PlanStage.match ? 'prepare' : 'return',
          measured: duration);
    }
  }

  void finish() {
    enter(null);
    _watch.stop();
  }

  LiveTiming snapshot([Map? warning]) {
    // Printing and transferring the warning pixels can itself take time.
    // Stop the active phase at the warning, before that transfer.
    final limit = warning?['flutter'] as int?;
    final elapsed = limit == null
        ? _watch.elapsedMilliseconds
        : _watch.elapsedMilliseconds.clamp(0, limit);
    final active = _active;
    final native = warning ?? _native;
    final phase = native['phase'] as String?;
    final stages = <String, int>{
      for (final key in [
        'scan',
        'settle',
        'draw',
        'move',
        'retry',
        'uncovered',
        'projection'
      ])
        if (native[key] case final int ms) key: ms,
    };
    for (final entry in _stages.entries) {
      stages[entry.key] = (stages[entry.key] ?? 0) + entry.value;
    }
    if (active != null) {
      stages[active] =
          (stages[active] ?? 0) + (elapsed - _since).clamp(0, elapsed);
    }
    // A liveBoard packet was sent before Dart started processing it. A
    // warning already includes elapsed processing time in the native total.
    final extra = warning == null ? elapsed : 0;
    return LiveTiming(
        id,
        stages,
        phase == 'flutter' || phase == null ? active : phase,
        (native['total'] as int? ?? 0) + extra,
        native['wait'] == null ? null : (native['wait'] as int) + extra,
        native['scans'] as int?);
  }
}

// An immutable snapshot. A late planner reply must never change the time
// printed on a timeout, even when the user saves the report much later.
class LiveTiming {
  LiveTiming(this.id, Map<String, int> stages, this.phase, this.total,
      this.wait, this.scans)
      : stages = Map.unmodifiable(stages);
  final int id, total;
  final int? wait, scans;
  final Map<String, int> stages;
  final String? phase;

  // The first draw of a regular diagnostic happens after the Dart reply.
  LiveTiming withDisplay(Map native) => LiveTiming(
      id,
      {
        ...stages,
        if (native['draw'] case final int ms) 'draw': ms,
        if (native['move'] case final int ms) 'move': ms,
      },
      native['phase'] as String?,
      native['total'] as int? ?? total,
      native['wait'] as int? ?? wait,
      scans);

  static const _labels = {
    'scan': '牌面识别',
    'settle': '等待稳定',
    'decode': '解析牌面',
    'queue': '等待评分',
    'match': '图案匹配',
    'prepare': '准备局面',
    'score': '策略评分',
    'return': '接收结果',
    'confirm': '确认异常帧',
    'draw': '悬浮绘制',
    'move': '核对取牌',
    'retry': '等待重试',
    'uncovered': '等待无遮挡画面',
    'projection': '等待共享画面',
  };

  String get summary {
    if (stages.isEmpty && wait != null) return '等待共享画面 $wait ms';
    return [
      if (wait != null) '累计等待 $wait ms',
      if (scans != null) '扫描 $scans 次',
      '${stages.containsKey("scan") ? "本帧" : "本次处理"} $total ms',
    ].join('  ·  ');
  }

  String get text => [summary, if (stages.isNotEmpty) details].join('\n');

  String get details {
    if (stages.isEmpty) return '';
    final rows = <String>[];
    String stage(String key) {
      final label = _labels[key]!;
      final duration = stages[key];
      if (duration == null) {
        final pending = _labels.keys.takeWhile((k) => k != key).contains(phase);
        return '$label ${pending ? "未开始" : "未执行"}';
      }
      final state = key == phase
          ? '（进行中）'
          : key == 'draw' && phase == 'drawFailed'
              ? '（失败）'
              : '';
      return '$label $duration ms$state';
    }

    void row(List<String> keys) {
      if (keys.isNotEmpty) rows.add(keys.map(stage).join('  ·  '));
    }

    // Always show the five main stages. Omit zero-length bookkeeping
    // intervals unless the timeout actually interrupted one of them.
    bool show(String key) => phase == key || (stages[key] ?? 0) > 0;
    row(['scan', 'settle']);
    row(['decode', 'queue', 'prepare'].where(show).toList());
    row(['match', 'score']);
    row([
      if (show('return')) 'return',
      if (stages.containsKey('confirm')) 'confirm'
    ]);
    row([
      'draw',
      ...['move', 'retry', 'uncovered', 'projection'].where(show)
    ]);
    return rows.join('\n');
  }
}
