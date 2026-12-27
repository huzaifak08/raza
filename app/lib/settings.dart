import 'dart:convert';
import 'dart:io';

/// What the app remembers on this computer. Never the team password.
class Settings {
  Settings._(this._file, this._values);

  factory Settings.load() {
    final folder = Platform.environment['APPDATA'];
    if (folder == null) return Settings._(null, {});
    final file = File('$folder/Raza/settings.json');
    try {
      final values = jsonDecode(file.readAsStringSync());
      if (values is Map<String, Object?>) return Settings._(file, values);
    } on FileSystemException {
      // The first time.
    } on FormatException {
      // Broken. Start again.
    }
    return Settings._(file, {});
  }

  final File? _file;
  final Map<String, Object?> _values;

  String _text(String key) => switch (_values[key]) {
    final String text => text,
    _ => '',
  };

  String get name => _text('name');
  set name(String name) => _set('name', name);

  bool get mic => _values['mic'] != false;
  set mic(bool on) => _set('mic', on);

  /// Empty for the normal one.
  String get micId => _text('micId');
  set micId(String id) => _set('micId', id);
  String get cameraId => _text('cameraId');
  set cameraId(String id) => _set('cameraId', id);

  /// The people who were invited from here, latest first.
  List<String> get recentEmails => switch (_values['recentEmails']) {
    final List<Object?> list => list.whereType<String>().toList(),
    _ => const [],
  };
  set recentEmails(List<String> emails) => _set('recentEmails', emails);

  void _set(String key, Object value) {
    if (_values[key] == value) return;
    _values[key] = value;
    try {
      _file?.parent.createSync(recursive: true);
      _file?.writeAsStringSync(jsonEncode(_values));
    } on FileSystemException {
      // It just has to be chosen again next time.
    }
  }
}
