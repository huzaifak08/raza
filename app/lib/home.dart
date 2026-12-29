import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'recent_meetings.dart';
import 'recent_meetings_view.dart';
import 'settings.dart';
import 'theme.dart';
import 'update_dialog.dart';
import 'updates.dart';

/// Start a meeting with the team password, or join one with its link.
class Home extends StatefulWidget {
  const Home({super.key, required this.onMeeting, required this.updates, required this.settings});
  final Settings settings;
  final void Function(MeetingLink link) onMeeting;
  final Updates updates;

  @override
  State<Home> createState() => _HomeState();
}

class _HomeState extends State<Home> {
  final _link = TextEditingController();
  final _password = TextEditingController();
  String? _linkError;
  String? _passwordError;
  bool _creating = false;

  @override
  void initState() {
    super.initState();
    widget.updates.addListener(_askToUpdate);
    _askToUpdate(); // it may have been found during a call
  }

  @override
  void dispose() {
    widget.updates.removeListener(_askToUpdate);
    _link.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Once each time the app is opened. After "Later", the button in the corner stays.
  void _askToUpdate() {
    final updates = widget.updates;
    if (updates.newest == null || updates.asked) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && !updates.asked) showUpdate(context, updates);
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  void _join() {
    final link = MeetingLink.parse(_link.text);
    if (link != null) return widget.onMeeting(link);
    setState(
      () => _linkError = 'Paste a whole Raza meeting link, like https://raza.huzaifakhan.com/m/…',
    );
  }

  Future<void> _create() async {
    if (_creating || _password.text.isEmpty) return;
    setState(() {
      _creating = true;
      _passwordError = null;
    });
    try {
      final link = await createMeeting(MeetingLink.live, _password.text);
      if (mounted) widget.onMeeting(link);
    } on RazaException catch (error) {
      if (mounted) setState(() => _passwordError = error.message);
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) => RazaPage(
    child: Column(
      spacing: 20,
      children: [
        const Text.rich(
          TextSpan(
            text: 'Meet, share and point at things ',
            children: [
              TextSpan(
                text: 'together',
                style: TextStyle(color: Look.accentLight),
              ),
            ],
          ),
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 34,
            height: 1.35,
            fontWeight: FontWeight.w700,
            letterSpacing: -0.5,
          ),
        ),
        const Text(
          'Share your screen and see everyone’s cursor on it, each with a name.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 16, height: 1.5, color: Color(0xffb8b8b8)),
        ),
        if (toRejoin(widget.settings.recentMeetings, DateTime.now()) case final meeting?)
          Rejoin(meeting: meeting, onMeeting: widget.onMeeting),
        // Next to each other if there is room.
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 20,
          runSpacing: 20,
          children: [
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 14,
                children: [
                  Labelled(
                    'Meeting link',
                    child: TextField(
                      controller: _link,
                      autofocus: true,
                      decoration: const InputDecoration(hintText: 'Paste the link you got'),
                      onSubmitted: (_) => _join(),
                    ),
                  ),
                  if (_linkError case final error?) ErrorText(error),
                  FilledButton(onPressed: _join, child: const Text('Join')),
                  const Row(
                    spacing: 12,
                    children: [
                      Expanded(child: Divider(color: Look.line)),
                      Text('or start your own', style: TextStyle(fontSize: 14, color: Look.muted)),
                      Expanded(child: Divider(color: Look.line)),
                    ],
                  ),
                  Labelled(
                    'Team password',
                    child: TextField(
                      controller: _password,
                      obscureText: true,
                      onSubmitted: (_) => _create(),
                    ),
                  ),
                  if (_passwordError case final error?) ErrorText(error),
                  ListenableBuilder(
                    listenable: _password,
                    builder: (context, _) => TextButton(
                      onPressed: _creating || _password.text.isEmpty ? null : _create,
                      child: Text(_creating ? 'Creating…' : 'New meeting'),
                    ),
                  ),
                ],
              ),
            ),
            RecentMeetings(settings: widget.settings, onMeeting: widget.onMeeting),
          ],
        ),
        if (version.isNotEmpty)
          const Text('Version $version', style: TextStyle(fontSize: 12, color: Look.muted)),
      ],
    ),
  );
}
