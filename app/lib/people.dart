import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import 'call.dart' show Signal;
import 'connection.dart';
import 'door.dart';
import 'meeting.dart';
import 'theme.dart';

/// Who waits to be let in, and who is in the call. Like src/PeoplePanel.tsx.
class PeoplePanel extends StatelessWidget {
  const PeoplePanel({super.key, required this.meeting, required this.onAdd, required this.onClose});
  final Meeting meeting;
  final VoidCallback onAdd;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Container(
    width: 320,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Look.panel,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0x1affffff)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('People', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            ),
            RoundButton(
              icon: Icons.close,
              label: 'Close people',
              width: 40,
              height: 40,
              style: RoundStyle.clear,
              onPressed: onClose,
            ),
          ],
        ),
        TextButton.icon(
          onPressed: onAdd,
          icon: const Icon(Icons.person_add_alt, size: 20),
          label: const Text('Add people'),
        ),
        Expanded(
          child: ListView(
            children: [
              if (meeting.door.asking.isNotEmpty) ...[
                const _Title('Waiting to join'),
                WaitingList(meeting.door),
                const SizedBox(height: 20),
              ],
              const _Title('In the call'),
              for (final person in meeting.people) _person(person),
            ],
          ),
        ),
      ],
    ),
  );

  Widget _person(Participant person) {
    final connection = connectionOf(person.connectionQuality, person.attributes['speed']);
    final mic = person.isMicrophoneEnabled();
    return SizedBox(
      height: 44,
      child: Row(
        spacing: 8,
        children: [
          CircleAvatar(radius: 5, backgroundColor: Meeting.colourOf(person)),
          Expanded(
            child: Text(
              '${person.name}${meeting.isMe(person) ? ' (you)' : ''}'
              '${person == meeting.presenter ? ' · sharing' : ''}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (connection != null) Signal(connection.strength, connection.speed),
          Tooltip(
            message: mic ? 'Microphone on' : 'Muted',
            child: Icon(
              mic ? Icons.mic_none : Icons.mic_off,
              size: 20,
              color: mic ? Look.text : Look.muted,
            ),
          ),
        ],
      ),
    );
  }
}

class _Title extends StatelessWidget {
  const _Title(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: Text(
      text,
      style: const TextStyle(fontSize: 13.6, fontWeight: FontWeight.w600, color: Look.muted),
    ),
  );
}
