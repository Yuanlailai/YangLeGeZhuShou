import 'package:flutter/material.dart';

import 'game_window.dart';
import 'preview.dart';

// Dismissing the dialog keeps the current target. Choosing automatic mode
// explicitly returns a selection with no window.
typedef WindowChoice = ({GameWindow? window});

class WindowPicker extends StatefulWidget {
  const WindowPicker({super.key, required this.current, required this.load});

  final GameWindow? current;
  final Future<List<GameWindow>> Function() load;

  @override
  State<WindowPicker> createState() => _WindowPickerState();
}

class _WindowPickerState extends State<WindowPicker> {
  Future<List<GameWindow>>? _windows;

  Widget _option(GameWindow? window) {
    final selected = widget.current?.handle == window?.handle &&
        widget.current?.pid == window?.pid;
    final title = window?.title ?? '自动查找';
    final detail = window == null
        ? '自动识别微信或抖音游戏窗口'
        : '${window.width} × ${window.height}  ·  位置 (${window.x}, ${window.y})';
    return ListTile(
      selected: selected,
      selectedTileColor: mint,
      selectedColor: green,
      contentPadding: const EdgeInsets.symmetric(horizontal: 16),
      leading: Icon(window == null
          ? Icons.center_focus_strong_rounded
          : Icons.web_asset_rounded),
      title: Tooltip(
          message: window == null ? title : '$title · PID ${window.pid}',
          child: Text(title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 15, fontWeight: FontWeight.w600))),
      subtitle:
          Text(detail, style: const TextStyle(fontSize: 12, color: muted)),
      trailing: selected ? const Icon(Icons.check_rounded, size: 20) : null,
      onTap: () => Navigator.pop(context, (window: window)),
    );
  }

  @override
  Widget build(BuildContext context) => Dialog(
        insetPadding: const EdgeInsets.all(16),
        backgroundColor: Colors.white,
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420, maxHeight: 500),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 10, 8, 8),
              child: Row(children: [
                const Expanded(
                    child: Text('选择游戏窗口',
                        style: TextStyle(
                            fontSize: 18, fontWeight: FontWeight.bold))),
                TextButton.icon(
                    onPressed: () => setState(() => _windows = null),
                    icon: const Icon(Icons.refresh_rounded, size: 18),
                    label: const Text('刷新')),
              ]),
            ),
            _option(null),
            const Divider(height: 1, color: line),
            Flexible(
              child: FutureBuilder<List<GameWindow>>(
                future: _windows ??= widget.load(),
                builder: (_, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done) {
                    return const Padding(
                        padding: EdgeInsets.all(24),
                        child: CircularProgressIndicator());
                  }
                  final windows = snapshot.data;
                  if (windows == null || windows.isEmpty) {
                    return Padding(
                        padding: const EdgeInsets.all(22),
                        child: Text(windows == null
                            ? '无法读取窗口列表，请刷新重试。'
                            : '没有可选窗口，请打开或还原游戏窗口后刷新。'));
                  }
                  return ListView.builder(
                      shrinkWrap: true,
                      itemCount: windows.length,
                      itemBuilder: (_, i) => _option(windows[i]));
                },
              ),
            ),
            const Divider(height: 1, color: line),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 4, 8, 4),
              child: Row(children: [
                const Expanded(
                    child: Text('手动选择后只识别该窗口。',
                        style: TextStyle(fontSize: 12, color: muted))),
                TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('取消')),
              ]),
            ),
          ]),
        ),
      );
}
