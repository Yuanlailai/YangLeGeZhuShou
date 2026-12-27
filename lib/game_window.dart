import 'dart:ffi';
import 'dart:isolate';

import 'bindings.dart';
import 'round.dart' show WindowKey;

final _owner =
    tileLibrary.lookupFunction<Uint32 Function(Int64), int Function(int)>(
        'tile_window_owner');

bool windowIsOpen(WindowKey key) =>
    key.pid != 0 && _owner(key.handle) == key.pid;

typedef GameWindow = ({
  int handle,
  int pid,
  String title,
  int width,
  int height,
  int x,
  int y,
});

// Mirrors WindowEntry in capture_win.cpp. Only copied metadata leaves the
// isolate, and only the handle and owning PID are used for capture.
final class _WindowEntry extends Struct {
  @Int64()
  external int handle;
  @Uint32()
  external int pid;
  @Int32()
  external int width;
  @Int32()
  external int height;
  @Int32()
  external int x;
  @Int32()
  external int y;
  @Array(256)
  external Array<Uint16> title;

  GameWindow copy() => (
        handle: handle,
        pid: pid,
        title: String.fromCharCodes(
            [for (var i = 0; i < 256 && title[i] != 0; i++) title[i]]),
        width: width,
        height: height,
        x: x,
        y: y,
      );
}

final _list = tileLibrary.lookupFunction<
    Int32 Function(Pointer<_WindowEntry>, Int32),
    int Function(Pointer<_WindowEntry>, int)>('tile_list_windows');

Future<List<GameWindow>> listGameWindows() => Isolate.run(() {
      var capacity = 64;
      while (true) {
        final buffer = allocateBuffer(sizeOf<_WindowEntry>() * capacity);
        try {
          final entries = buffer.cast<_WindowEntry>();
          final count = _list(entries, capacity);
          if (count < 0) throw StateError('EnumWindows');
          if (count <= capacity) {
            return [for (var i = 0; i < count; i++) entries[i].copy()];
          }
          capacity = count * 2;
        } finally {
          releaseBuffer(buffer);
        }
      }
    });
