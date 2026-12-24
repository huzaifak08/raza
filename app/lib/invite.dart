import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'theme.dart';

/// The box for emailing the meeting link to people.
class InviteDialog extends StatefulWidget {
  const InviteDialog({super.key, required this.link, required this.name, required this.onCopyLink});
  final MeetingLink link;
  final String name;
  final Future<void> Function() onCopyLink;

  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  final _emails = TextEditingController();
  bool _busy = false;
  bool _copied = false;
  String? _sent;
  String? _error;

  @override
  void dispose() {
    _emails.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final list = _emails.text.split(RegExp(r'[,;\s]+')).where((e) => e.isNotEmpty).toList();
    if (list.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _sent = _error = null;
    });
    String? sent, problem;
    try {
      final failed = await sendInvites(widget.link, widget.name, list);
      final done = list.where((e) => !failed.contains(e));
      if (done.isNotEmpty) sent = 'Invite sent to ${done.join(', ')}.';
      if (failed.isNotEmpty) {
        problem = 'Could not send to ${failed.join(', ')}. Copy the link instead.';
      }
      if (mounted) _emails.text = failed.join(', ');
    } on RazaException catch (error) {
      problem = error.message;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _sent = sent;
      _error = problem;
    });
  }

  Future<void> _copy() async {
    await widget.onCopyLink();
    if (mounted) setState(() => _copied = true);
  }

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
          const Text('Add people', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          Labelled(
            'Email addresses',
            child: TextField(
              controller: _emails,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(hintText: 'name@example.com'),
              onSubmitted: (_) => _send(),
            ),
          ),
          const Text(
            'They get an email with a button to join. For more than one person, put a comma between '
            'addresses.',
            style: smallMuted,
          ),
          if (_sent case final sent?) Text(sent),
          if (_error case final error?) ErrorText(error),
          Row(
            spacing: 10,
            children: [
              TextButton(onPressed: _copy, child: Text(_copied ? 'Copied' : 'Copy link')),
              const Spacer(),
              TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close')),
              ListenableBuilder(
                listenable: _emails,
                builder: (context, _) => FilledButton(
                  onPressed: _busy || _emails.text.trim().isEmpty ? null : _send,
                  child: Text(_busy ? 'Sending…' : 'Send'),
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
