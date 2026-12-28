import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'theme.dart';
import 'updates.dart';

/// Asks whether to update now. Stays open while the new version downloads.
class UpdateDialog extends StatefulWidget {
  const UpdateDialog(this.updates, {super.key});
  final Updates updates;

  @override
  State<UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<UpdateDialog> {
  Updates get _updates => widget.updates;

  Future<void> _install() async {
    await _updates.install();
    // Only the Store version is still open now. There, the person goes on in the Store.
    if (mounted && _updates.fromStore && !_updates.failed) Navigator.pop(context);
  }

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
                    ? 'The Microsoft Store opens. Press Update there.'
                    : 'Update from ${_updates.current} to ${_updates.newest}? Raza closes, updates '
                          'and opens again.',
              ),
              if (_updates.failed)
                ErrorText(
                  _updates.fromStore
                      ? 'Could not open the Store. Open it yourself and look for updates.'
                      : 'Could not download it. Check your internet and try again.',
                ),
              if (_updates.installing && !_updates.fromStore) ...[
                LinearProgressIndicator(
                  value: _updates.percent / 100,
                  backgroundColor: Look.line,
                  borderRadius: BorderRadius.circular(4),
                ),
                Text('Downloading… ${_updates.percent}%', style: smallMuted),
              ],
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                spacing: 10,
                children: [
                  TextButton(onPressed: _later, child: const Text('Later')),
                  // Without focus, so that Enter does not press it when someone is just typing.
                  FilledButton(
                    onPressed: _updates.installing ? null : _install,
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
