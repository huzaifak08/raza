import 'dart:convert';
import 'dart:io';

import 'package:flutter_webrtc/flutter_webrtc.dart' show DesktopCapturerSource;
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'meeting.dart';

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
    this.inVideo = false,
    this.logFile,
    this.tryOut,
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
      tryOut: value('try'),
      share: arguments.contains('--share'),
      inVideo: arguments.contains('--cursors-in-video'),
    );
  }

  final String? link;
  final String? name;
  final bool share;
  final bool inVideo;
  final String? logFile;
  final String? tryOut;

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

const _accent = Color(0xfff25d0d);

class RazaApp extends StatelessWidget {
  const RazaApp({super.key, this.options = const Options()});
  final Options options;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Raza',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: _accent,
        primary: _accent,
        onPrimary: Colors.white,
        surface: const Color(0xff15141b),
        brightness: Brightness.dark,
      ),
    ),
    home: Home(options: options),
  );
}

class Home extends StatefulWidget {
  const Home({super.key, required this.options});
  final Options options;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  late final _link = TextEditingController(text: widget.options.link);
  late final _name = TextEditingController(text: widget.options.name);
  Meeting? _meeting;
  bool _joining = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    if (widget.options.link != null) _join();
  }

  @override
  void dispose() {
    _link.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _join() async {
    final link = MeetingLink.parse(_link.text);
    final name = _name.text.trim();
    if (link == null || name.isEmpty) {
      setState(
        () => _message = link == null
            ? 'Paste a whole Raza meeting link, like https://raza.huzaifakhan.com/m/…'
            : 'Please enter your name.',
      );
      return;
    }
    setState(() {
      _joining = true;
      _message = null;
    });
    final meeting = Meeting(
      cursorsInVideo: widget.options.inVideo,
      log: widget.options.log,
      tryOut: widget.options.tryOut?.split(',') ?? const [],
    );
    try {
      await meeting.join(link, name);
      meeting.addListener(_onChange);
      setState(() => _meeting = meeting);
      if (widget.options.share) await meeting.share((await meeting.screens()).first);
    } on RazaException catch (error) {
      if (_meeting == null) await meeting.close();
      if (mounted) setState(() => _message = error.message);
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  void _onChange() {
    final meeting = _meeting;
    if (meeting == null || meeting.endedBecause == null) return;
    meeting.removeListener(_onChange);
    setState(() {
      _message = meeting.endedBecause;
      _meeting = null;
    });
    // Not while it is still telling its listeners.
    Future(meeting.close);
  }

  @override
  Widget build(BuildContext context) {
    final meeting = _meeting;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(28),
            child: meeting != null
                ? CallView(meeting: meeting)
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 16,
                    children: [
                      Text('Raza', style: Theme.of(context).textTheme.headlineMedium),
                      const Text(
                        'Windows test: share your screen and see your team’s cursors on it.',
                      ),
                      TextField(
                        controller: _link,
                        decoration: const InputDecoration(
                          labelText: 'Meeting link',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      TextField(
                        controller: _name,
                        maxLength: 40,
                        decoration: const InputDecoration(
                          labelText: 'Your name',
                          border: OutlineInputBorder(),
                          counterText: '',
                        ),
                        onSubmitted: (_) => _joining ? null : _join(),
                      ),
                      if (_message case final message?)
                        Text(message, style: const TextStyle(color: Color(0xffff8a8a))),
                      FilledButton(
                        onPressed: _joining ? null : _join,
                        child: Text(_joining ? 'Joining…' : 'Join meeting'),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }
}

class CallView extends StatefulWidget {
  const CallView({super.key, required this.meeting});
  final Meeting meeting;

  @override
  State<CallView> createState() => _CallViewState();
}

class _CallViewState extends State<CallView> {
  String? _error;

  Future<void> _try(Future<void> Function() action) async {
    setState(() => _error = null);
    try {
      await action();
    } on RazaException catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  Future<void> _share() async {
    final screens = await widget.meeting.screens();
    if (!mounted) return;
    if (screens.isEmpty) throw const RazaException('No screen was found.');
    final screen = screens.length == 1 ? screens.first : await _choose(screens);
    if (screen != null) await widget.meeting.share(screen);
  }

  Future<DesktopCapturerSource?> _choose(List<DesktopCapturerSource> screens) => showDialog(
    context: context,
    builder: (context) => SimpleDialog(
      title: const Text('Which screen?'),
      children: [
        for (final (i, screen) in screens.indexed)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, screen),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              spacing: 6,
              children: [
                if (screen.thumbnail case final picture? when picture.isNotEmpty)
                  Image.memory(picture, width: 240, gaplessPlayback: true),
                Text('Screen ${i + 1}'),
              ],
            ),
          ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final meeting = widget.meeting;
    return ListenableBuilder(
      listenable: meeting,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 12,
        children: [
          Text(
            meeting.sharing ? 'You are sharing your screen' : 'In the meeting',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          for (final person in meeting.people)
            Row(
              spacing: 10,
              children: [
                CircleAvatar(radius: 6, backgroundColor: Color(Meeting.colourOf(person))),
                Expanded(child: Text(person.name, overflow: TextOverflow.ellipsis)),
              ],
            ),
          const SizedBox(height: 4),
          if (_error case final error?)
            Text(error, style: const TextStyle(color: Color(0xffff8a8a))),
          FilledButton(
            onPressed: meeting.busy
                ? null
                : () => _try(meeting.sharing ? meeting.stopSharing : _share),
            child: Text(meeting.sharing ? 'Stop sharing' : 'Share entire screen'),
          ),
          if (meeting.sharing)
            OutlinedButton(
              onPressed: meeting.busy ? null : () => _try(meeting.toggleCursors),
              child: Text(meeting.cursorsOn ? 'Turn cursors off' : 'Turn cursors on'),
            ),
          OutlinedButton(
            onPressed: meeting.busy ? null : () => _try(meeting.toggleMic),
            child: Text(meeting.micOn ? 'Mute' : 'Turn microphone on'),
          ),
          TextButton(onPressed: () => _try(meeting.leave), child: const Text('Leave')),
        ],
      ),
    );
  }
}
