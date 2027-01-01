import 'dart:io';

import 'package:flutter/services.dart';

import 'file_dialogs.dart';

/// Short notes made for Raza, in sounds/.
enum CallSound { join, leave, message }

enum StoreInstall { done, cancelled, failed }

/// The app's own window (windows/runner/flutter_window.cpp).
abstract final class AppWindow {
  static const _channel = MethodChannel('raza/window');

  static void Function(int percent)? _onStoreProgress;
  static void Function()? _onMute;
  static void Function(bool played)? onSoundPlayed;
  static void Function(String link)? _onLink;

  static void _listen() => _channel.setMethodCallHandler((call) async {
    switch (call.method) {
      case 'storeProgress':
        _onStoreProgress?.call(call.arguments as int);
      case 'mute':
        _onMute?.call();
      case 'link':
        await _takeLink();
      case 'soundPlayed':
        onSoundPlayed?.call(call.arguments as bool);
    }
  });

  /// Tells about each meeting link that opens the app, also the one that started it. There is only
  /// one Raza window, so a link may come while it is already open (windows/runner/main.cpp).
  static Future<void> openLinks(void Function(String link) onLink) async {
    _onLink = onLink;
    _listen();
    try {
      await _takeLink();
    } on MissingPluginException {
      // Not on Windows.
    }
  }

  static Future<void> _takeLink() async {
    final link = await _channel.invokeMethod<String>('takeLink') ?? '';
    if (link.isNotEmpty) _onLink?.call(link);
  }

  /// Ctrl+Alt+M in any app. Returns false if another app uses that already. Null turns it off.
  static Future<bool> muteShortcut(void Function()? onMute) async {
    _listen();
    _onMute = onMute;
    try {
      return await _channel.invokeMethod<bool>('muteShortcut', onMute != null) ?? false;
    } on MissingPluginException {
      return false; // not on Windows
    }
  }

  /// The one Windows uses for calls, or empty.
  static Future<String> defaultSpeaker() async =>
      await _channel.invokeMethod<String>('defaultSpeaker') ?? '';

  /// On the [speaker] with this id, or on the default one.
  static Future<void> playSound(CallSound sound, String speaker) async {
    _listen();
    final folder = File(Platform.resolvedExecutable).parent.path;
    try {
      await _channel.invokeMethod<void>('playSound', {
        'file': '$folder/data/flutter_assets/sounds/${sound.name}.wav',
        'speaker': speaker,
      });
    } on MissingPluginException {
      // Not on Windows.
    }
  }

  /// Pictures and files that were copied in another app. Empty if there is text, because that is pasted
  /// already.
  static Future<List<PickedFile>> clipboardFiles({
    void Function(Map<String, Object?> event)? log,
  }) async {
    try {
      final found = await _channel.invokeMapMethod<String, Object?>('clipboardFiles') ?? const {};
      log?.call({
        'event': 'clipboard',
        'png': (found['png'] as Uint8List?)?.length,
        'paths': (found['paths'] as List?)?.length,
        'error': found['error'],
      });
      if (found['png'] case final Uint8List png when png.isNotEmpty) {
        return [(name: 'Picture.png', bytes: png, size: png.length)];
      }
      return await readFiles([...?(found['paths'] as List?)?.cast<String>()]);
    } on MissingPluginException {
      return const []; // not on Windows
    }
  }

  static Future<void> fullScreen(bool on) => _channel.invokeMethod('fullScreen', on);

  /// Keeps the display from turning off during a call.
  static Future<void> keepAwake(bool on) => _channel.invokeMethod('keepAwake', on);

  /// Whether the Microsoft Store has a newer version. Only for the version from the Store.
  static Future<bool> hasStoreUpdate() async =>
      await _channel.invokeMethod<bool>('hasStoreUpdate') ?? false;

  /// Windows asks for permission, installs that version and closes the app. Tells how it ended if
  /// the app is still open then.
  static Future<StoreInstall> installStoreUpdate(void Function(int percent) onProgress) async {
    _listen();
    _onStoreProgress = onProgress;
    try {
      // Windows.Services.Store.StorePackageUpdateState
      return switch (await _channel.invokeMethod<int>('installStoreUpdate')) {
        3 => StoreInstall.done,
        4 => StoreInstall.cancelled,
        _ => StoreInstall.failed,
      };
    } finally {
      _onStoreProgress = null;
    }
  }

  static Future<void> cancelStoreUpdate() => _channel.invokeMethod('cancelStoreUpdate');
}
