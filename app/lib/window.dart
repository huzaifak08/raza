import 'package:flutter/services.dart';

enum StoreInstall { done, cancelled, failed }

/// The app's own window (windows/runner/flutter_window.cpp).
abstract final class AppWindow {
  static const _channel = MethodChannel('raza/window');

  static Future<void> fullScreen(bool on) => _channel.invokeMethod('fullScreen', on);

  /// Keeps the display from turning off during a call.
  static Future<void> keepAwake(bool on) => _channel.invokeMethod('keepAwake', on);

  /// Whether the Microsoft Store has a newer version. Only for the version from the Store.
  static Future<bool> hasStoreUpdate() async =>
      await _channel.invokeMethod<bool>('hasStoreUpdate') ?? false;

  /// Windows asks for permission, installs that version and closes the app. Tells how it ended if
  /// the app is still open then.
  static Future<StoreInstall> installStoreUpdate(void Function(int percent) onProgress) async {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'storeProgress') onProgress(call.arguments as int);
    });
    try {
      // Windows.Services.Store.StorePackageUpdateState
      return switch (await _channel.invokeMethod<int>('installStoreUpdate')) {
        3 => StoreInstall.done,
        4 => StoreInstall.cancelled,
        _ => StoreInstall.failed,
      };
    } finally {
      _channel.setMethodCallHandler(null);
    }
  }

  static Future<void> cancelStoreUpdate() => _channel.invokeMethod('cancelStoreUpdate');
}
