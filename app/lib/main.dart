import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'call.dart';
import 'home.dart';
import 'island.dart';
import 'meeting.dart';
import 'pre_join.dart';
import 'settings.dart';
import 'theme.dart';
import 'update_dialog.dart';
import 'updates.dart';
import 'window.dart';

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
    this.pretend,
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
      pretend: value('pretend-version'),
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

  /// An older version, to test updating.
  final String? pretend;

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
  late final _updates = Updates(current: widget.options.pretend ?? version);
  late final _island = Island(settings: _settings, log: widget.options.log);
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
    if (_updates.fromStore) {
      unawaited(
        AppWindow.hasStoreUpdate().then(
          (found) => options.log?.call({'event': 'store-update', 'found': found}),
          onError: (Object error) =>
              options.log?.call({'event': 'store-update', 'error': '$error'}),
        ),
      );
      // There is none on a test machine, so this only shows that asking for it works.
      unawaited(
        AppWindow.installStoreUpdate((_) {}).then(
          (result) => options.log?.call({'event': 'store-install', 'result': result.name}),
          onError: (Object error) =>
              options.log?.call({'event': 'store-install', 'error': '$error'}),
        ),
      );
    }
    await _join((
      name: options.name ?? 'Test',
      mic: false,
      camera: options.camera,
      micId: '',
      cameraId: '',
      speakerId: '',
    ));
    final meeting = _meeting;
    if (options.share && meeting != null) await meeting.share((await meeting.screens()).first);
  }

  Future<void> _join(Choices choices) async {
    final meeting = Meeting(
      cursorsInVideo: widget.options.inVideo,
      log: widget.options.log,
      onSound: _play,
    );
    try {
      await meeting.join(_link!, choices);
    } on RazaException {
      await meeting.close();
      rethrow;
    }
    meeting.addListener(_onChange);
    _island.start(meeting);
    setState(() {
      _meeting = meeting;
      _message = null;
    });
  }

  void _play(CallSound sound) {
    if (!_settings.sounds) return;
    final log = widget.options.log;
    if (log != null) {
      AppWindow.onSoundPlayed = (played) => log({'event': 'sound', 'played': played});
      log({'event': 'play', 'sound': sound.name});
    }
    unawaited(AppWindow.playSound(sound, _settings.speakerId));
  }

  void _onChange() {
    final meeting = _meeting;
    if (meeting == null || meeting.endedBecause == null) return;
    meeting.removeListener(_onChange);
    _island.end(meeting.endedBecause!);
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
    return Stack(
      children: [
        _page(),
        // Not during a call, because updating closes the app.
        Positioned(
          top: 16,
          right: 20,
          child: Material(type: MaterialType.transparency, child: UpdateButton(_updates)),
        ),
      ],
    );
  }

  Widget _page() {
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
