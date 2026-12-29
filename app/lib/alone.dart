import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// How long someone can be the only one in a meeting before this asks.
const askWhenAloneFor = Duration(minutes: 3);
const _leaveAfter = Duration(seconds: 30);

/// Notices when this person has been the only one in the meeting for a while, and then counts down
/// until they leave by themselves. Not part of what is on the screen, because Flutter draws nothing
/// while the app is minimized.
class Alone extends ChangeNotifier {
  Alone(this._leave);
  final Future<void> Function({required bool byItself}) _leave;
  Timer? _wait;
  Timer? _countdown;

  /// Seconds until leaving, or null while there is nothing to ask.
  int? get left => _left;
  int? _left;

  void update({required bool alone}) {
    if (!alone) {
      _wait?.cancel();
      _wait = null;
      if (_left != null) _stop();
    } else if (_left == null) {
      _wait ??= Timer(askWhenAloneFor, _ask);
    }
  }

  void _ask() {
    _wait = null;
    _left = _leaveAfter.inSeconds;
    _countdown = Timer.periodic(const Duration(seconds: 1), (_) {
      _left = _left! - 1;
      if (_left! <= 0) {
        leave(byItself: true);
      } else {
        notifyListeners();
      }
    });
    notifyListeners();
  }

  void _stop() {
    _countdown?.cancel();
    _left = null;
    notifyListeners();
  }

  /// Asks again if this person is still alone after the same time.
  void stay() {
    _stop();
    update(alone: true);
  }

  void leave({bool byItself = false}) {
    _countdown?.cancel();
    unawaited(_leave(byItself: byItself));
  }

  @override
  void dispose() {
    _wait?.cancel();
    _countdown?.cancel();
    super.dispose();
  }
}

String leavingText(int left) =>
    'Leaving automatically in $left ${left == 1 ? 'second' : 'seconds'}';

/// Asks someone who may have forgotten to leave. Works like src/AloneDialog.tsx.
class AloneDialog extends StatelessWidget {
  const AloneDialog({super.key, required this.alone});
  final Alone alone;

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
          ListenableBuilder(
            listenable: alone,
            builder: (context, _) => Text(leavingText(alone.left ?? 0)),
          ),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            spacing: 10,
            children: [
              TextButton(onPressed: alone.leave, child: const Text('Leave')),
              FilledButton(autofocus: true, onPressed: alone.stay, child: const Text('Stay')),
            ],
          ),
        ],
      ),
    ),
  );
}
