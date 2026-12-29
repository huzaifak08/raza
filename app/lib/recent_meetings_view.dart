import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'recent_meetings.dart';
import 'settings.dart';
import 'theme.dart';

/// Offers the meeting this person was in a moment ago.
class Rejoin extends StatelessWidget {
  const Rejoin({super.key, required this.meeting, required this.onMeeting});
  final RecentMeeting meeting;
  final void Function(MeetingLink link) onMeeting;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(maxWidth: 560),
    padding: const EdgeInsets.fromLTRB(20, 8, 8, 8),
    decoration: BoxDecoration(color: Look.glassStrong, borderRadius: BorderRadius.circular(36)),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 16,
      children: [
        Flexible(
          child: Text.rich(
            TextSpan(
              text: 'You just left ',
              children: [
                TextSpan(
                  text: switch (meeting) {
                    _ when meeting.name.isNotEmpty => meeting.name,
                    _ when meeting.people.isNotEmpty =>
                      'a meeting with ${meeting.people.join(', ')}',
                    _ => 'a meeting',
                  },
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ],
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            minimumSize: const Size(0, 40),
            padding: const EdgeInsets.symmetric(horizontal: 20),
          ),
          onPressed: () => onMeeting(meeting.link),
          child: const Text('Rejoin'),
        ),
      ],
    ),
  );
}

/// The last meetings on this computer.
class RecentMeetings extends StatefulWidget {
  const RecentMeetings({super.key, required this.settings, required this.onMeeting});
  final Settings settings;
  final void Function(MeetingLink link) onMeeting;

  @override
  State<RecentMeetings> createState() => _RecentMeetingsState();
}

class _RecentMeetingsState extends State<RecentMeetings> {
  MeetingLink? _naming;

  List<RecentMeeting> get _list => widget.settings.recentMeetings;

  void _save(Iterable<RecentMeeting> list) =>
      setState(() => widget.settings.recentMeetings = sortMeetings(list));

  void _change(RecentMeeting changed) =>
      _save([for (final m in _list) m.link == changed.link ? changed : m]);

  @override
  Widget build(BuildContext context) {
    final list = _list;
    if (list.isEmpty) return const SizedBox.shrink();
    final now = DateTime.now();
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          const Padding(
            padding: EdgeInsets.only(bottom: 6),
            child: Text(
              'Recent meetings',
              style: TextStyle(fontSize: 17.6, fontWeight: FontWeight.w700),
            ),
          ),
          for (final m in list)
            m.link == _naming
                ? _NameField(
                    key: ValueKey(m.link),
                    name: m.name,
                    onDone: (name) {
                      _naming = null;
                      _change(m.copyWith(name: name));
                    },
                  )
                : _item(m, now),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Flexible(child: Text('Only saved on this computer.', style: smallMuted)),
              if (list.any((m) => !m.pinned))
                TextButton(
                  style: TextButton.styleFrom(
                    minimumSize: const Size(0, 34),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    textStyle: const TextStyle(fontSize: 14),
                  ),
                  onPressed: () => _save(_list.where((m) => m.pinned)),
                  child: Text(list.any((m) => m.pinned) ? 'Clear all but pinned' : 'Clear all'),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _item(RecentMeeting m, DateTime now) => Material(
    type: MaterialType.transparency,
    child: InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => widget.onMeeting(m.link),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 7),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 2,
                children: [
                  Text(
                    m.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    m.details(now),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: smallMuted,
                  ),
                ],
              ),
            ),
            _small(Icons.edit_outlined, 'Name', m, () => setState(() => _naming = m.link)),
            _small(
              m.pinned ? Icons.push_pin : Icons.push_pin_outlined,
              m.pinned ? 'Unpin' : 'Pin',
              m,
              () => _change(m.copyWith(pinned: !m.pinned)),
            ),
            // A pinned one cannot be removed by accident: its link may not be anywhere else.
            if (!m.pinned)
              _small(Icons.close, 'Remove', m, () => _save(_list.where((o) => o.link != m.link))),
          ],
        ),
      ),
    ),
  );

  Widget _small(IconData icon, String label, RecentMeeting m, VoidCallback onPressed) => IconButton(
    icon: Icon(icon, size: 18, color: label == 'Unpin' ? Look.accentLight : Look.soft),
    tooltip: '$label ${m.title}',
    constraints: const BoxConstraints.tightFor(width: 34, height: 34),
    padding: EdgeInsets.zero,
    style: IconButton.styleFrom(tapTargetSize: MaterialTapTargetSize.shrinkWrap),
    onPressed: onPressed,
  );
}

/// Enter or a click somewhere else keeps the name, Escape does not.
class _NameField extends StatefulWidget {
  const _NameField({super.key, required this.name, required this.onDone});
  final String name;
  final void Function(String name) onDone;

  @override
  State<_NameField> createState() => _NameFieldState();
}

class _NameFieldState extends State<_NameField> {
  late final _text = TextEditingController(text: widget.name);
  bool _over = false;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done(String name) {
    if (_over) return;
    _over = true;
    widget.onDone(name.trim());
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: CallbackShortcuts(
      bindings: {const SingleActivator(LogicalKeyboardKey.escape): () => _done(widget.name)},
      child: TextField(
        controller: _text,
        autofocus: true,
        maxLength: 40,
        decoration: const InputDecoration(hintText: 'Name, like Daily standup', counterText: ''),
        onSubmitted: _done,
        onTapOutside: (_) => _done(_text.text),
      ),
    ),
  );
}
