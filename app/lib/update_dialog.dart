import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'updates.dart';

/// Always in the corner outside a call. Looks for a newer version, and offers it once there is one.
class UpdateButton extends StatefulWidget {
  const UpdateButton(this.updates, {super.key});
  final Updates updates;

  @override
  State<UpdateButton> createState() => _UpdateButtonState();
}

class _UpdateButtonState extends State<UpdateButton> {
  bool _checking = false;
  String _answer = '';
  Timer? _hideAnswer;

  @override
  void dispose() {
    _hideAnswer?.cancel();
    super.dispose();
  }

  Future<void> _check() async {
    _hideAnswer?.cancel();
    setState(() {
      _checking = true;
      _answer = 'Checking…';
    });
    final result = await widget.updates.check();
    if (!mounted) return;
    setState(() {
      _checking = false;
      _answer = switch (result) {
        CheckResult.found => '',
        CheckResult.upToDate => 'You have the newest version.',
        CheckResult.failed => 'Could not check. Try again later.',
      };
    });
    if (result == CheckResult.found) return showUpdate(context, widget.updates);
    _hideAnswer = Timer(const Duration(seconds: 5), () => setState(() => _answer = ''));
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.updates,
    builder: (context, _) {
      if (!widget.updates.possible) return const SizedBox.shrink();
      if (widget.updates.newest != null) {
        return FilledButton.icon(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 18),
          ),
          onPressed: () => showUpdate(context, widget.updates),
          icon: const Icon(Icons.download_rounded, size: 20),
          label: const Text('Update'),
        );
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 10,
        children: [
          Semantics(liveRegion: true, child: Text(_answer, style: smallMuted)),
          if (_checking)
            const SizedBox.square(
              dimension: 40,
              child: Padding(
                padding: EdgeInsets.all(11),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          else
            RoundButton(
              icon: Icons.update_rounded,
              label: 'Check for updates',
              onPressed: _check,
              width: 40,
              height: 40,
            ),
        ],
      );
    },
  );
}

void showUpdate(BuildContext context, Updates updates) {
  updates.asked = true;
  unawaited(
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => UpdateDialog(updates),
    ),
  );
}

/// Asks whether to update now. Stays open while the new version downloads.
class UpdateDialog extends StatefulWidget {
  const UpdateDialog(this.updates, {super.key});
  final Updates updates;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  Updates get _updates => widget.updates;

  void _later() {
    _updates.later();
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => PopScope(
    onPopInvokedWithResult: (popped, _) {
      if (popped) scheduleMicrotask(_updates.later); // also with Escape
    },
    child: Dialog(
      backgroundColor: Colors.transparent,
      child: GlassCard(
        width: 440,
        child: ListenableBuilder(
          listenable: _updates,
          builder: (context, _) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            spacing: 16,
            children: [
              const Text(
                'A new version of Raza is available',
                style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
              ),
              Text(
                _updates.fromStore
                    ? 'Windows asks you first. Then Raza closes and updates. If it does not open again '
                          'by itself, open it from the Start menu.'
                    : 'Update from ${_updates.current} to ${_updates.newest}? Raza closes, updates '
                          'and opens again.',
              ),
              if (_updates.failed)
                ErrorText(
                  _updates.fromStore
                      ? 'Could not open the Store. Open it yourself and look for updates.'
                      : 'Could not download it. Check your internet and try again.',
                ),
              if (_updates.note.isNotEmpty) Text(_updates.note, style: smallMuted),
              if (_updates.installing) ...[
                LinearProgressIndicator(
                  // The Store says nothing while Windows is still asking.
                  value: _updates.fromStore && _updates.percent == 0
                      ? null
                      : _updates.percent / 100,
                  backgroundColor: Look.line,
                  borderRadius: BorderRadius.circular(4),
                ),
                Text(
                  _updates.fromStore && _updates.percent == 0
                      ? 'Waiting for Windows…'
                      : 'Downloading… ${_updates.percent}%',
                  style: smallMuted,
                ),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 10,
                children: [
                  TextButton(onPressed: _later, child: const Text('Later')),
                  // Without focus, so that Enter does not press it when someone is just typing.
                  FilledButton(
                    onPressed: _updates.installing ? null : _updates.install,
                    child: const Text('Update now'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );
}
