import 'package:flutter/services.dart';

/// The app's own window (windows/runner/flutter_window.cpp).
abstract final class AppWindow {
  static const _channel = MethodChannel('raza/window');

  static Future<void> fullScreen(bool on) => _channel.invokeMethod('fullScreen', on);

  /// Keeps the display from turning off during a call.
  static Future<void> keepAwake(bool on) => _channel.invokeMethod('keepAwake', on);

  /// Whether the Microsoft Store has a newer version. Only for the version from the Store.
  static Future<bool> hasStoreUpdate() async =>
      await _channel.invokeMethod<bool>('hasStoreUpdate') ?? false;
}
