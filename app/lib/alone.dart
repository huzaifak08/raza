import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// How long someone can be the only one in a meeting before this asks.
const askWhenAloneFor = Duration(minutes: 3);
const _leaveAfter = Duration(seconds: 30);

/// Asks someone who may have forgotten to leave. Works like src/AloneDialog.tsx.
class AloneDialog extends StatefulWidget {
  const AloneDialog({super.key, required this.onLeave});
  final void Function({required bool byItself}) onLeave;

  @override
  State<AloneDialog> createState() => _AloneDialogState();
}

class _AloneDialogState extends State<AloneDialog> {
  int _left = _leaveAfter.inSeconds;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      setState(() => _left--);
      if (_left > 0) return;
      timer.cancel();
      widget.onLeave(byItself: true);
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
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
          const Text(
            'Are you still there?',
            style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
          ),
          const Text('You are the only one in this meeting.'),
          Text('Leaving automatically in $_left ${_left == 1 ? 'second' : 'seconds'}'),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 10,
            children: [
              TextButton(
                onPressed: () => widget.onLeave(byItself: false),
                child: const Text('Leave'),
              ),
              FilledButton(
                autofocus: true,
                onPressed: () => Navigator.pop(context),
                child: const Text('Stay'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}
