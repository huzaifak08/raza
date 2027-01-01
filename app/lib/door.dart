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

  List<Asking> get asking => [
    for (final MapEntry(:key, :value) in _asking.entries) (id: key, name: value.name),
  ];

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
    for (final person in _asking.values) {
      person.gone.cancel();
    }
    super.dispose();
  }
}

/// Over the call, for each person who wants to join.
class DoorView extends StatelessWidget {
  const DoorView(this.door, {super.key});
  final Door door;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: door,
    builder: (context, _) => Column(
      mainAxisSize: MainAxisSize.min,
      spacing: 8,
      children: [
        for (final person in door.asking)
          Container(
            key: ValueKey(person.id),
            constraints: const BoxConstraints(maxWidth: 560),
            padding: const EdgeInsets.fromLTRB(20, 10, 10, 10),
            decoration: BoxDecoration(
              color: Look.panel,
              borderRadius: BorderRadius.circular(32),
              border: Border.all(color: Look.line),
              boxShadow: const [
                BoxShadow(color: Color(0x99000000), blurRadius: 32, offset: Offset(0, 8)),
              ],
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 8,
              children: [
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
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
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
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
          ),
      ],
    ),
  );
}
