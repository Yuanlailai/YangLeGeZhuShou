import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'failure.dart' show images;

/// Android only. Root authorization and the armed switch live in the app
/// process. The two timing preferences survive a restart.
class RootPanel extends StatefulWidget {
  const RootPanel({super.key, this.channel = images});
  final MethodChannel channel;

  @override
  State<RootPanel> createState() => _RootPanelState();
}

class _RootPanelState extends State<RootPanel> with WidgetsBindingObserver {
  bool? _root;
  bool _enabled = false,
      _busy = false,
      _overlay = false,
      _notifications = false;
  int _delay = 600, _interval = 1200;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _request('rootState');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _request('rootState');
  }

  Future<void> _request(String method, {bool? enabled}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final result = await widget.channel.invokeMapMethod<String, dynamic>(
          method,
          method == 'configureTap'
              ? {
                  'enabled': enabled ?? _enabled,
                  'delay': _delay,
                  'interval': _interval
                }
              : null);
      if (!mounted || result == null) return;
      _error = null;
      _root = result['root'] as bool?;
      _enabled = result['enabled'] == true;
      _overlay = result['overlay'] == true;
      _notifications = result['notifications'] == true;
      _delay = result['delay'] as int;
      _interval = result['interval'] as int;
    } on PlatformException {
      _error = '无法读取设置，请重试';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _timing(String title, int value, int min, int max,
          ValueChanged<int> update) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text('$title  ·  $value 毫秒',
            style: const TextStyle(fontWeight: FontWeight.w600)),
        Slider(
          value: value.toDouble(),
          min: min.toDouble(),
          max: max.toDouble(),
          divisions: (max - min) ~/ 50,
          label: '$value ms',
          onChanged: _busy ? null : (v) => setState(() => update(v.round())),
          onChangeEnd: (_) => _request('configureTap'),
        ),
      ]);

  @override
  Widget build(BuildContext context) {
    final status = _root == null
        ? '未检测'
        : _root!
            ? '已授权'
            : '不可用或被拒绝';
    final missing = [if (!_overlay) '悬浮窗', if (!_notifications) '通知'];
    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      clipBehavior: Clip.antiAlias,
      child: ExpansionTile(
        shape: const Border(),
        title: const Text('Root 自动点击',
            style: TextStyle(fontWeight: FontWeight.bold)),
        subtitle:
            Text(_enabled ? '已开启 · 金框出现后 $_delay 毫秒' : '已关闭 · Root $status'),
        childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text('检测时请在 Root 管理器中允许授权。助手会尝试开启悬浮窗和通知，屏幕共享仍需手动确认。'),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _busy ? null : () => _request('authorizeRoot'),
            child: Text(_busy ? '处理中…' : '检测并授权 Root'),
          ),
          if (_error != null) Text(_error!),
          if (_root == true)
            Text(missing.isEmpty ? '悬浮窗和通知已授权' : '请手动允许${missing.join('、')}权限'),
          SwitchListTile.adaptive(
            contentPadding: EdgeInsets.zero,
            title: const Text('自动点击金框首选'),
            value: _enabled,
            onChanged: _busy || _root != true
                ? null
                : (v) => _request('configureTap', enabled: v),
          ),
          const Text('按共享画面识别牌局，不限小程序宿主。道具、试探和复活请手动操作。查看牌局截图或离开游戏前，请点小羊暂停。'),
          const SizedBox(height: 14),
          _timing('金框出现后延时', _delay, 150, 5000, (v) => _delay = v),
          _timing('两次点击最短间隔', _interval, 500, 10000, (v) => _interval = v),
        ],
      ),
    );
  }
}
