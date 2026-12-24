import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// Set when GitHub Actions builds the app. Without it there are no updates.
const version = String.fromEnvironment('RAZA_VERSION');

/// The Microsoft Store version (windows/store) has its manifest next to the app. The Store updates it.
final _fromStore = File('${File(Platform.resolvedExecutable).parent.path}/AppxManifest.xml')
    .existsSync();
const _releases = 'https://github.com/huzaifak08/raza/releases';

/// Downloads the newest version in the background, from this project's releases on GitHub
/// (.github/workflows/windows.yml). It is installed only when the person says so.
class Updates extends ChangeNotifier {
  File? _installer;
  bool _busy = false;
  bool get ready => _installer != null;

  Future<void> check() async {
    if (version.isEmpty || !Platform.isWindows || _fromStore || _busy || ready) return;
    _busy = true;
    try {
      final response = await http
          .get(Uri.parse('$_releases/latest/download/update.json'))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return;
      final news = jsonDecode(response.body);
      if (news case {'version': final String newest, 'sha256': final String hash}
          when isNewer(newest, version)) {
        final setup = await http
            .get(Uri.parse('$_releases/download/v$newest/raza-setup.exe'))
            .timeout(const Duration(minutes: 10));
        // A download that was cut off must not be installed.
        if (setup.statusCode != 200 || '${sha256.convert(setup.bodyBytes)}' != hash) return;
        final folder = await Directory.systemTemp.createTemp('raza-update-');
        _installer = await File('${folder.path}/raza-setup.exe').writeAsBytes(setup.bodyBytes);
        notifyListeners();
      }
    } on Exception catch (error) {
      debugPrint('No update: $error'); // offline, for example. Next time.
    } finally {
      _busy = false;
    }
  }

  /// Closes the app. The installer starts the new one.
  Future<void> install() async {
    final installer = _installer;
    if (installer == null) return;
    await Process.start(installer.path, ['/SILENT'], mode: ProcessStartMode.detached);
    exit(0);
  }
}

/// Compares versions like 0.2.31. Anything else is never newer.
bool isNewer(String candidate, String current) {
  List<int>? numbers(String text) => RegExp(r'^\d{1,6}\.\d{1,6}\.\d{1,6}$').hasMatch(text)
      ? text.split('.').map(int.parse).toList()
      : null;
  final a = numbers(candidate), b = numbers(current);
  if (a == null || b == null) return false;
  for (var i = 0; i < 3; i++) {
    if (a[i] != b[i]) return a[i] > b[i];
  }
  return false;
}
