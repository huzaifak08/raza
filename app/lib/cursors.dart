import 'package:flutter/services.dart';

import 'pointing.dart';

/// Draws cursors on top of everything on the shared monitor (windows/runner/cursor_overlay.cpp).
class Cursors {
  static const _channel = MethodChannel('raza/cursors');

  /// Returns whether Windows leaves the cursors out of the shared video. If not, the viewers
  /// already see them in the video and must not draw them again.
  Future<bool> start(int screen, {bool inVideo = false}) async =>
      await _channel.invokeMethod<bool>('start', {'screen': screen, 'inVideo': inVideo}) ?? false;

  Future<void> stop() => _channel.invokeMethod('stop');

  Future<void> point(String id, String name, int colour, Pointing pointing) =>
      pointing.type == PointingType.leave
      ? leave(id)
      : _channel.invokeMethod('point', {
          'id': id,
          'name': name,
          'colour': colour,
          'x': pointing.x,
          'y': pointing.y,
          'ping': pointing.type == PointingType.ping,
        });

  Future<void> leave(String id) => _channel.invokeMethod('leave', {'id': id});

  /// What Windows really did with someone's cursor. For the automatic test.
  Future<Map<Object?, Object?>?> probe(String id) => _channel.invokeMapMethod('probe', {'id': id});
}
