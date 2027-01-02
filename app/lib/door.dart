import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'theme.dart';

/// Messages from the server about people who want to join, as on the website (src/useDoor.ts).
const doorTopic = 'door';

/// People who wait ask again every two seconds, until they give up.
const _goneAfter = Duration(seconds: 8);

/// A question that was on its way when someone answered.
const _answeredFor = Duration(seconds: 5);

/// How long it shows that someone came. A little longer than a new message, because it has a button.
const _knockLasts = Duration(seconds: 10);

typedef Asking = ({String id, String name});

/// The people who want to join. Anyone in the call can let them in.
class Door extends ChangeNotifier {
  Door({required this.answer, required this.onNew, required this.onError});
  final Future<void> Function(String id, {required bool ok}) answer;
  final void Function(String name) onNew;
  final void Function(String message) onError;

  final Map<String, ({String name, Timer gone})> _asking = {};
  final Map<String, DateTime> _answered = {};
  bool _closed = false;
  String? _knock;
  Timer? _knockTimer;

  List<Asking> get asking => [
    for (final MapEntry(:key, :value) in _asking.entries) (id: key, name: value.name),
  ];

  /// Who just came, for a moment. After that, the person is only in the People panel.
  Asking? get knock {
    final person = _asking[_knock];
    return person == null ? null : (id: _knock!, name: person.name);
  }

  void hideKnock() {
    _knockTimer?.cancel();
    if (_knock == null) return;
    _knock = null;
    notifyListeners();
  }

  void receive(List<int> data) {
    final Object? message;
    try {
      message = jsonDecode(utf8.decode(data));
    } on FormatException {
      return;
    }
    if (message is! Map) return;
    final id = message['id'];
    if (id is! String) return;
    if (message['done'] == true) return _remove(id);
    final answered = _answered[id];
    if (answered != null && DateTime.now().difference(answered) < _answeredFor) return;
    final name = message['name'];
    final before = _asking[id];
    before?.gone.cancel();
    _asking[id] = (
      name: name is String ? name : 'Guest',
      gone: Timer(_goneAfter, () {
        _asking.remove(id);
        notifyListeners();
      }),
    );
    if (before != null) return;
    _knock = id;
    _knockTimer?.cancel();
    _knockTimer = Timer(_knockLasts, hideKnock);
    onNew(_asking[id]!.name);
    notifyListeners();
  }

  void _remove(String id) {
    _answered[id] = DateTime.now();
    _asking.remove(id)?.gone.cancel();
    notifyListeners();
  }

  Future<void> decide(String id, {required bool ok}) async {
    _remove(id);
    try {
      await answer(id, ok: ok);
    } on RazaException {
      if (_closed) return;
      _answered.remove(id); // they ask again in a moment
      onError('Could not answer. Please try again.');
    }
  }

  @override
  void dispose() {
    _closed = true;
    _knockTimer?.cancel();
    for (final person in _asking.values) {
      person.gone.cancel();
    }
    super.dispose();
  }
}

/// Shows for a moment that someone wants to join, like a new message (ChatPeek).
class DoorKnock extends StatelessWidget {
  const DoorKnock({super.key, required this.door, required this.onOpen});
  final Door door;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final person = door.knock;
    if (person == null) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 352),
      child: Material(
        color: Look.panel,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Look.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 6, 6),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                Flexible(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(
                          text: person.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const TextSpan(text: ' wants to join'),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 14.4),
                  ),
                ),
                FilledButton(
                  onPressed: () => door.decide(person.id, ok: true),
                  child: const Text('Let in'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Everyone who waits, in the People panel.
class WaitingList extends StatelessWidget {
  const WaitingList(this.door, {super.key});
  final Door door;

  @override
  Widget build(BuildContext context) => Column(
    spacing: 8,
    children: [
      for (final person in door.asking)
        Row(
          key: ValueKey(person.id),
          spacing: 8,
          children: [
            Expanded(child: Text(person.name, maxLines: 2, overflow: TextOverflow.ellipsis)),
            TextButton(
              onPressed: () => door.decide(person.id, ok: false),
              child: const Text('Decline'),
            ),
            FilledButton(
              onPressed: () => door.decide(person.id, ok: true),
              child: const Text('Let in'),
            ),
          ],
        ),
    ],
  );
}
