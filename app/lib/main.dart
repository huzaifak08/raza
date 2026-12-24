import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart' show Helper;
// ignore: depend_on_referenced_packages
import 'package:logger/logger.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'call.dart';
import 'home.dart';
import 'meeting.dart';
import 'pre_join.dart';
import 'settings.dart';
import 'theme.dart';
import 'updates.dart';

void main(List<String> arguments) {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(RazaApp(options: Options.parse(arguments)));
}

/// Only used by the automatic test (app/e2e).
class Options {
  const Options({
    this.link,
    this.name,
    this.share = false,
    this.camera = false,
    this.inVideo = false,
    this.logFile,
  });

  factory Options.parse(List<String> arguments) {
    String? value(String key) => arguments
        .where((a) => a.startsWith('--$key='))
        .map((a) => a.substring(key.length + 3))
        .firstOrNull;
    return Options(
      link: value('link'),
      name: value('name'),
      logFile: value('log'),
      share: arguments.contains('--share'),
      camera: arguments.contains('--camera'),
      inVideo: arguments.contains('--cursors-in-video'),
    );
  }

  final String? link;
  final String? name;
  final bool share;
  final bool camera;
  final bool inVideo;
  final String? logFile;

  void Function(Map<String, Object?>)? get log {
    final path = logFile;
    if (path == null) return null;
    final file = File(path);
    return (event) => file.writeAsStringSync(
      '${jsonEncode({'at': DateTime.now().millisecondsSinceEpoch, ...event})}\n',
      mode: FileMode.append,
      flush: true,
    );
  }
}

class RazaApp extends StatelessWidget {
  const RazaApp({super.key, this.options = const Options()});
  final Options options;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Raza',
    debugShowCheckedModeBanner: false,
    theme: razaTheme,
    home: Root(options: options),
  );
}

/// Shows home, the join screen, the call, or why the call ended.
class Root extends StatefulWidget {
  const Root({super.key, required this.options});
  final Options options;

  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> {
  final _settings = Settings.load();
  final _updates = Updates();
  MeetingLink? _link;
  Meeting? _meeting;

  /// Why the last call ended.
  String? _message;

  @override
  void initState() {
    super.initState();
    final options = widget.options;
    if (options.link case final link?) {
      _link = MeetingLink.parse(link);
      unawaited(_joinForTest());
    } else {
      unawaited(_updates.check());
    }
  }

  @override
  void dispose() {
    _updates.dispose();
    super.dispose();
  }

  Future<void> _joinForTest() async {
    final options = widget.options;
    if (options.camera) {
      Helper.setLogger(
        Logger(filter: _All(), printer: SimplePrinter(), output: _Out(options)),
        'info',
      );
    }
    await _join((
      name: options.name ?? 'Test',
      mic: false,
      camera: options.camera,
      micId: '',
      cameraId: '',
    ));
    final meeting = _meeting;
    if (options.share && meeting != null) await meeting.share((await meeting.screens()).first);
  }

  Future<void> _join(Choices choices) async {
    final meeting = Meeting(cursorsInVideo: widget.options.inVideo, log: widget.options.log);
    try {
      await meeting.join(_link!, choices);
    } on RazaException {
      await meeting.close();
      rethrow;
    }
    meeting.addListener(_onChange);
    setState(() {
      _meeting = meeting;
      _message = null;
    });
  }

  void _onChange() {
    final meeting = _meeting;
    if (meeting == null || meeting.endedBecause == null) return;
    meeting.removeListener(_onChange);
    // A dialog may still be open over the call.
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _message = meeting.endedBecause;
      _meeting = null;
    });
    unawaited(_updates.check());
    // Not while it is still telling its listeners, and after the call is off the screen.
    WidgetsBinding.instance.addPostFrameCallback((_) => meeting.close());
  }

  void _goHome() => setState(() => _link = _message = null);

  @override
  Widget build(BuildContext context) {
    if (_meeting case final meeting?) return CallView(meeting: meeting, settings: _settings);
    if (_message case final message?) {
      return RazaPage(
        onHome: _goHome,
        child: GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              Text(
                message,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
              ),
              FilledButton(
                onPressed: () => setState(() => _message = null),
                child: const Text('Rejoin'),
              ),
              TextButton(onPressed: _goHome, child: const Text('Back to home')),
            ],
          ),
        ),
      );
    }
    if (_link == null) {
      return Home(updates: _updates, onMeeting: (link) => setState(() => _link = link));
    }
    return PreJoin(settings: _settings, onJoin: _join, onHome: _goHome);
  }
}

class _All extends LogFilter {
  @override
  bool shouldLog(LogEvent event) => true;
}

class _Out extends LogOutput {
  _Out(this.options);
  final Options options;
  @override
  void output(OutputEvent event) {
    for (final line in event.lines) {
      if (RegExp('_ds.cc|video_capture|vcm|sink_filter|media_stream', caseSensitive: false).hasMatch(line)) {
        options.log?.call({'event': 'webrtc', 'text': line.trim()});
      }
    }
  }
}
