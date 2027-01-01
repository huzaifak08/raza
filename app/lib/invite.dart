import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'recent_emails.dart';
import 'settings.dart';
import 'theme.dart';

/// The box for emailing the meeting link to people.
class InviteDialog extends StatefulWidget {
  const InviteDialog({
    super.key,
    required this.link,
    required this.name,
    required this.settings,
    required this.onCopyLink,
  });
  final MeetingLink link;
  final String name;
  final Settings settings;
  final Future<void> Function() onCopyLink;

  @override
  State<InviteDialog> createState() => _InviteDialogState();
}

class _InviteDialogState extends State<InviteDialog> {
  final _emails = TextEditingController();
  final _focus = FocusNode();
  bool _busy = false;
  bool _copied = false;
  String? _sent;
  String? _error;

  @override
  void dispose() {
    _emails.dispose();
    _focus.dispose();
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
      final done = list.where((e) => !failed.contains(e)).toList();
      if (done.isNotEmpty) {
        sent = 'Invite sent to ${done.join(', ')}.';
        widget.settings.recentEmails = rememberEmails(done, widget.settings.recentEmails);
      }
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

  void _pick(String text) {
    _emails.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    _focus.requestFocus();
  }

  void _forget(String email) => setState(() {
    widget.settings.recentEmails = [
      for (final e in widget.settings.recentEmails)
        if (e != email) e,
    ];
  });

  Widget _recent() => ListenableBuilder(
    listenable: _emails,
    builder: (context, _) {
      final suggested = suggestEmails(_emails.text, widget.settings.recentEmails);
      if (suggested.emails.isEmpty) return const SizedBox.shrink();
      return ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 144),
        child: SingleChildScrollView(
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Recent', style: smallMuted),
              for (final email in suggested.emails)
                InputChip(
                  label: Text(email, overflow: TextOverflow.ellipsis),
                  tooltip: 'Add $email',
                  deleteIcon: const Icon(Icons.close, size: 16),
                  deleteButtonTooltipMessage: 'Remove from recent',
                  onPressed: () => _pick(suggested.pick(email)),
                  onDeleted: () => _forget(email),
                  shape: const StadiumBorder(),
                  side: BorderSide.none,
                ),
            ],
          ),
        ),
      );
    },
  );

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
              focusNode: _focus,
              autofocus: true,
              keyboardType: TextInputType.emailAddress,
              decoration: const InputDecoration(hintText: 'name@example.com'),
              onSubmitted: (_) => _send(),
            ),
          ),
          _recent(),
          const Text(
            'They get an email with a button to join, and come in directly. People with only the link '
            'ask first. For more than one person, put a comma between addresses.',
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
