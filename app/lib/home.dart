import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'theme.dart';
import 'updates.dart';

/// Start a meeting with the team password, or join one with its link.
class Home extends StatefulWidget {
  const Home({super.key, required this.onMeeting, required this.updates});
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
  void dispose() {
    _link.dispose();
    _password.dispose();
    super.dispose();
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
        _UpdateBar(widget.updates),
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
        if (version.isNotEmpty)
          const Text('Version $version', style: TextStyle(fontSize: 12, color: Look.muted)),
      ],
    ),
  );
}

class _UpdateBar extends StatelessWidget {
  const _UpdateBar(this.updates);
  final Updates updates;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: updates,
    builder: (context, _) => updates.ready
        ? Container(
            padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
            decoration: BoxDecoration(
              color: Look.panel,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: Look.line),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 16,
              children: [
                const Text('A new version of Raza is ready.'),
                FilledButton(onPressed: updates.install, child: const Text('Restart to update')),
              ],
            ),
          )
        : const SizedBox.shrink(),
  );
}
