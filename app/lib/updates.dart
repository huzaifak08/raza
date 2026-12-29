import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show PlatformException;
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import 'window.dart';

/// Set when GitHub Actions builds the app. Without it there are no updates.
const version = String.fromEnvironment('RAZA_VERSION');

/// The Microsoft Store version (windows/store) has its manifest next to the app. The Store updates it.
final _fromStore = File('${File(Platform.resolvedExecutable).parent.path}/AppxManifest.xml')
    .existsSync();
const _releases = 'https://github.com/huzaifak08/raza/releases';

const _storePage = 'ms-windows-store://pdp/?productid=9P3VDC75N1V5';

enum CheckResult { found, upToDate, failed }

/// Looks for a newer version each time the app opens, and after each call, and when the person
/// asks for it. It is installed only when they say so (update_dialog.dart).
///
/// The version from our website gets it from this project's releases on GitHub
/// (.github/workflows/windows.yml), and downloads it while the person decides. The version from the
/// Store asks Windows, because Microsoft may still be checking what is on GitHub.
class Updates extends ChangeNotifier {
  Updates({
    this.current = version,
    this.releases = _releases,
    bool? fromStore,
    bool? supported,
    this.start = _start,
    this.open = launchUrl,
  }) : fromStore = fromStore ?? _fromStore,
       _supported = supported ?? Platform.isWindows;

  final String current;
  final String releases;
  final bool fromStore;
  final bool _supported;
  final Future<void> Function(String program, List<String> arguments) start;
  final Future<bool> Function(Uri page) open;

  static Future<void> _start(String program, List<String> arguments) =>
      Process.start(program, arguments, mode: ProcessStartMode.detached);

  Future<CheckResult>? _check;
  bool _disposed = false;
  String _hash = '';
  Future<File?>? _download;

  /// The newest version, if it is newer than this one. Empty when only the Store knows its number.
  String? newest;

  /// Whether the person was asked about it since the app was opened.
  bool asked = false;

  /// Waiting for the download, to install it right after.
  bool installing = false;
  int percent = 0;
  bool failed = false;

  /// What to do now, when the Store did not close this older version.
  String note = '';

  /// Without this, there is nothing to look for, for example while developing.
  bool get possible => current.isNotEmpty && _supported;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  Future<CheckResult> check() => _check ??= _look().whenComplete(() => _check = null);

  Future<CheckResult> _look() async {
    if (!possible) return CheckResult.failed;
    if (installing) return CheckResult.found;
    try {
      if (fromStore) {
        if (newest == null && await AppWindow.hasStoreUpdate()) newest = '';
      } else {
        final response = await http
            .get(Uri.parse('$releases/latest/download/update.json'))
            .timeout(const Duration(seconds: 20));
        if (response.statusCode != 200) return CheckResult.failed;
        final news = jsonDecode(response.body);
        if (news case {'version': final String version, 'sha256': final String hash}
            when isNewer(version, newest ?? current)) {
          newest = version;
          _hash = hash;
          asked = failed = false;
          _download = _fetch(version, hash);
        }
      }
      if (newest == null) return CheckResult.upToDate;
      _changed();
      return CheckResult.found;
    } on Exception catch (error) {
      debugPrint('No update: $error'); // offline, for example. Next time.
      return CheckResult.failed;
    }
  }

  /// Nothing if it could not be downloaded.
  Future<File?> _fetch(String version, String hash) async {
    final client = http.Client();
    try {
      percent = 0;
      final response = await client
          .send(http.Request('GET', Uri.parse('$releases/download/v$version/raza-setup.exe')))
          .timeout(const Duration(seconds: 20));
      if (response.statusCode != 200) return null;
      final bytes = BytesBuilder(copy: false);
      // Gives up when nothing arrives any more, but not on slow internet.
      await for (final part in response.stream.timeout(const Duration(seconds: 60))) {
        bytes.add(part);
        final now = bytes.length * 100 ~/ (response.contentLength ?? bytes.length);
        if (now == percent) continue;
        percent = now;
        if (installing) _changed();
      }
      final setup = bytes.takeBytes();
      // A download that was cut off must not be installed.
      if ('${sha256.convert(setup)}' != hash) return null;
      final folder = await Directory.systemTemp.createTemp('raza-update-');
      return await File('${folder.path}/raza-setup.exe').writeAsBytes(setup);
    } on Exception catch (error) {
      debugPrint('Download failed: $error');
      return null;
    } finally {
      client.close();
    }
  }

  /// Closes the app and lets the installer or the Store replace it.
  Future<void> install() async {
    final version = newest;
    if (version == null || installing) return;
    failed = false;
    note = '';
    installing = true;
    _changed();
    try {
      if (fromStore) {
        await _installFromStore();
      } else {
        final setup = await (_download ??= _fetch(version, _hash));
        if (!installing) return; // changed their mind
        if (setup == null) {
          _download = null;
          failed = true;
        } else {
          await start(setup.path, ['/SILENT']);
          exit(0);
        }
      }
    } on ProcessException catch (error) {
      debugPrint('Could not start the update: $error');
      failed = true;
    }
    installing = false;
    _changed();
  }

  Future<void> _installFromStore() async {
    percent = 0;
    var result = StoreInstall.failed;
    try {
      result = await AppWindow.installStoreUpdate((now) {
        percent = now;
        _changed();
      });
    } on Exception catch (error) {
      debugPrint('The Store could not install it: $error');
    }
    if (!installing) return; // changed their mind
    if (result == StoreInstall.done) note = 'It is installed. Close Raza and open it again.';
    if (result == StoreInstall.failed) {
      var opened = false;
      try {
        opened = await open(Uri.parse(_storePage));
      } on PlatformException catch (error) {
        debugPrint('Could not open the Store: $error');
      }
      failed = !opened;
      if (opened) note = 'The Microsoft Store opens. Press Update there.';
    }
  }

  /// Nothing may close the app any more, because the person may be in a call soon.
  void later() {
    if (installing && fromStore) {
      unawaited(AppWindow.cancelStoreUpdate().catchError((_) {}));
    }
    installing = false;
    _changed();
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
