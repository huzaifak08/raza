import 'dart:convert';
import 'dart:io';

import 'recent_meetings.dart';

const _mostPasses = 30;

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

  /// With a pass, someone comes into a meeting without asking (api.dart).
  Map<String, String> get _passes => switch (_values['passes']) {
    final Map<String, Object?> saved => {
      for (final MapEntry(:key, :value) in saved.entries)
        if (value is String) key: value,
    },
    _ => const {},
  };
  String passFor(String meeting) => _passes[meeting] ?? '';
  void savePass(String meeting, String pass) {
    if (pass.isEmpty || passFor(meeting) == pass) return;
    final others = _passes.entries.where((e) => e.key != meeting).toList();
    _set('passes', {
      for (final e in others.skip(
        others.length < _mostPasses ? 0 : others.length - _mostPasses + 1,
      ))
        e.key: e.value,
      meeting: pass,
    });
  }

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
