import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tile_snapshot/root_panel.dart';

void main() {
  testWidgets('Root is opt-in and timing changes retain the switch', (t) async {
    const channel = MethodChannel('test/automation');
    final calls = <String>[];
    final state = <String, dynamic>{
      'root': null,
      'enabled': false,
      'delay': 600,
      'interval': 1200,
    };
    final messenger = t.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'authorizeRoot') {
        state.addAll({'root': true, 'overlay': true, 'notifications': true});
      } else if (call.method == 'configureTap') {
        state.addAll(Map<String, dynamic>.from(call.arguments as Map));
      }
      return state;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await t.binding.setSurfaceSize(const Size(360, 840));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(const MaterialApp(
        home: Scaffold(
      body: SingleChildScrollView(child: RootPanel(channel: channel)),
    )));
    await t.pumpAndSettle();
    await t.tap(find.text('Root 自动点击'));
    await t.pumpAndSettle();
    expect(calls, ['rootState']);
    expect(t.widget<SwitchListTile>(find.byType(SwitchListTile)).onChanged,
        isNull);
    await t.tap(find.text('检测并授权 Root'));
    await t.pumpAndSettle();
    expect(find.text('悬浮窗和通知已授权'), findsOneWidget);
    expect(state['enabled'], false);
    await t.tap(find.text('自动点击金框首选'));
    await t.pumpAndSettle();
    expect(state['enabled'], true);
    await t.tap(find.byType(Slider).first);
    await t.pumpAndSettle();
    expect(state['delay'], greaterThan(600));
    expect(state['interval'], 1200);
    expect(state['enabled'], true);
    await t.tap(find.text('自动点击金框首选'));
    await t.pumpAndSettle();
    expect(state['enabled'], false);
  });
}
