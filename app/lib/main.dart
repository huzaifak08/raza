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
import 'recent_meetings.dart';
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

  /// A meeting to open once this one is left, or once joining is over.
  MeetingLink? _next;
  bool _joining = false;
  Waiting? _waiting;

  /// For the list of recent meetings.
  late DateTime _joinedAt;
  final Set<String> _people = {};
  Timer? _save;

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
    unawaited(AppWindow.openLinks(_openLink));
  }

  @override
  void dispose() {
    _save?.cancel();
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
    ), Waiting());
    final meeting = _meeting;
    if (options.share && meeting != null) await meeting.share((await meeting.screens()).first);
  }

  /// Someone opened a meeting link while the app was open, or with it.
  void _openLink(String text) {
    final link = MeetingLink.parse(text);
    widget.options.log?.call({'event': 'link', 'valid': link != null});
    if (link == null) return;
    _settings.savePass(link.meeting, link.pass);
    final meeting = _meeting;
    if (_joining || meeting != null && _next != null) {
      _next = link; // the question is already on the screen, or comes after joining
      if (_waiting?.asking.value ?? false) _waiting?.cancel(); // perhaps an invite to the same one
    } else if (meeting == null) {
      if (_updates.installing) return; // the app is about to close
      Navigator.of(context).popUntil((route) => route.isFirst);
      setState(() {
        _link = link;
        _message = null;
      });
    } else if (link != meeting.link) {
      _next = link;
      unawaited(_askToSwitch(meeting));
    }
  }

  Future<void> _askToSwitch(Meeting meeting) async {
    final leave = await showDialog<bool>(context: context, builder: (_) => const SwitchDialog());
    if (leave == true && _meeting == meeting) return meeting.leave(); // then _onChange opens it
    if (_meeting != null) _next = null;
  }

  Future<void> _join(Choices choices, Waiting waiting) async {
    _joining = true;
    _waiting = waiting;
    try {
      await _joinNow(choices, waiting);
    } finally {
      _joining = false;
      _waiting = null;
      final next = _next;
      _next = null;
      if (next != null && mounted) _openLink('$next');
    }
  }

  void _remember([Meeting? ended]) {
    final meeting = ended ?? _meeting;
    if (meeting == null) return;
    _settings.recentMeetings = rememberMeeting(
      _settings.recentMeetings,
      meeting.link,
      at: _joinedAt,
      now: DateTime.now(),
      people: _people,
    );
  }

  void _follow(Meeting meeting) {
    final now = DateTime.now();
    final before = _settings.recentMeetings.where((m) => m.link == meeting.link).firstOrNull;
    final goesOn = before != null && before.isRecent(now);
    _joinedAt = goesOn ? before.at : now;
    _people
      ..clear()
      ..addAll(goesOn ? before.people : const []);
    _meet(meeting);
    _remember(meeting);
    // So that it is also right after a crash.
    _save?.cancel();
    _save = Timer.periodic(const Duration(seconds: 30), (_) => _remember());
  }

  /// Whether someone new is there.
  bool _meet(Meeting meeting) {
    final before = _people.length;
    _people.addAll([
      for (final p in meeting.people)
        if (!meeting.isMe(p) && p.name.isNotEmpty) p.name,
    ]);
    return _people.length > before;
  }

  Future<void> _joinNow(Choices choices, Waiting waiting) async {
    final link = _link!;
    _settings.savePass(link.meeting, link.pass);
    final meeting = Meeting(
      cursorsInVideo: widget.options.inVideo,
      log: widget.options.log,
      onSound: _play,
    );
    try {
      await meeting.join(
        MeetingLink(link.server, link.meeting, pass: _settings.passFor(link.meeting)),
        choices,
        waiting,
      );
      _settings.savePass(link.meeting, meeting.link.pass);
    } on RazaException {
      await meeting.close();
      rethrow;
    }
    meeting.addListener(_onChange);
    _follow(meeting);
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
    if (meeting == null) return;
    if (meeting.endedBecause == null) {
      if (_meet(meeting)) _remember();
      return;
    }
    meeting.removeListener(_onChange);
    _save?.cancel();
    _remember(meeting);
    _island.end(meeting.endedBecause!);
    // A dialog may still be open over the call.
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() {
      _message = meeting.endedBecause;
      _meeting = null;
      if (_next case final next?) {
        _link = next;
        _message = _next = null;
      }
    });
    unawaited(_updates.check());
    // Not while it is still telling its listeners, and after the call is off the screen.
    WidgetsBinding.instance.addPostFrameCallback((_) => meeting.close());
  }

  void _goHome() {
    _waiting?.cancel();
    setState(() => _link = _message = null);
  }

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
      return Home(
        updates: _updates,
        settings: _settings,
        onMeeting: (link) => setState(() => _link = link),
      );
    }
    return PreJoin(key: ValueKey(_link), settings: _settings, onJoin: _join, onHome: _goHome);
  }
}

/// Asks before a link takes someone out of the meeting they are in.
class SwitchDialog extends StatelessWidget {
  const SwitchDialog({super.key});

  @override
  Widget build(BuildContext context) => Dialog(
    backgroundColor: Colors.transparent,
    child: GlassCard(
      width: 440,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 16,
        children: [
          const Text(
            'Leave this meeting?',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const Text('You opened a link to another meeting.'),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 10,
            children: [
              TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Stay')),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Leave and open it'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
