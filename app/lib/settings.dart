import 'dart:convert';
import 'dart:io';

import 'recent_meetings.dart';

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

  /// The small meeting window above other apps, and where its middle is along the top of the screen.
  bool get island => _values['island'] != false;
  set island(bool on) => _set('island', on);
  double get islandX => switch (_values['islandX']) {
    final num x => x.toDouble().clamp(0, 1),
    _ => 0.5,
  };
  set islandX(double x) => _set('islandX', x);

  /// Empty for the one Windows uses for calls.
  String get speakerId => _text('speakerId');
  set speakerId(String id) => _set('speakerId', id);

  /// When someone joins or leaves, or a message arrives.
  bool get sounds => _values['sounds'] != false;
  set sounds(bool on) => _set('sounds', on);

  /// The people who were invited from here, latest first.
  List<String> get recentEmails => switch (_values['recentEmails']) {
    final List<Object?> list => list.whereType<String>().toList(),
    _ => const [],
  };
  set recentEmails(List<String> emails) => _set('recentEmails', emails);

  /// Pinned ones first, then the latest.
  List<RecentMeeting> get recentMeetings => switch (_values['recentMeetings']) {
    final List<Object?> list => [for (final value in list) ?RecentMeeting.read(value)],
    _ => const [],
  };
  set recentMeetings(List<RecentMeeting> meetings) =>
      _set('recentMeetings', [for (final m in meetings) m.write()]);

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
