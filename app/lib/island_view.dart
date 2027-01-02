import 'package:material_ui/material_ui.dart';

import 'call.dart' show signalLook;
import 'connection.dart';
import 'offscreen.dart';
import 'theme.dart';

typedef IslandPerson = ({
  String id,
  String name,
  Color colour,
  bool me,
  bool mic,
  bool speaking,
  ({Strength strength, String? speed})? connection,
});

/// What the island shows about the meeting.
typedef IslandStatus = ({
  String time,
  List<IslandPerson> people,
  String? presenter,
  bool presenting, // this person
  bool mic,
  bool camera,
  bool cursors,
  bool busy,
  bool reconnecting,
  int unread,
  int waiting, // to be let in
  ({String name, Color colour, String text})? message, // the last one, if it is someone else's
  int messages,
  String? problem,
});

/// What someone who does not see the app wants to know at once, or null.
String? newsBetween(IslandStatus before, IslandStatus now) {
  if (now.problem != null && now.problem != before.problem) return now.problem;
  if (now.reconnecting != before.reconnecting) {
    return now.reconnecting ? 'Connection lost. Reconnecting…' : 'Connected again';
  }
  if (now.mic != before.mic) return now.mic ? 'Your microphone is on' : 'You are muted';
  final then = {for (final p in before.people) p.id};
  final here = {for (final p in now.people) p.id};
  final joined = [
    for (final p in now.people)
      if (!then.contains(p.id)) p.name,
  ];
  final left = [
    for (final p in before.people)
      if (!here.contains(p.id)) p.name,
  ];
  if (joined.isNotEmpty) return '${joined.join(' and ')} joined';
  if (left.isNotEmpty) return '${left.join(' and ')} left';
  if (now.messages > before.messages) {
    if (now.message case final message?) return '${message.name}: ${message.text}';
  }
  if (now.presenter != before.presenter && !now.presenting && !before.presenting) {
    return now.presenter != null
        ? '${now.presenter} is presenting'
        : '${before.presenter} stopped presenting';
  }
  return null;
}

/// Changes whenever the small island looks different.
String smallText(IslandStatus s) => [
  s.time,
  s.people.length,
  s.presenter,
  s.presenting,
  s.mic,
  s.reconnecting,
  s.unread,
  s.waiting,
].join(' ');

const _red = Color(0xffff6b6b);
const _green = Color(0xff4cd787);

/// Not a CircleAvatar, which changes its colour in an animation: nothing moves in a picture.
class _Circle extends StatelessWidget {
  const _Circle({required this.size, required this.colour, this.child});
  final double size;
  final Color colour;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: colour, shape: BoxShape.circle),
    child: child,
  );
}

class _Time extends StatelessWidget {
  const _Time(this.time, {this.size = 14});
  final String time;
  final double size;

  @override
  Widget build(BuildContext context) => Text(
    time,
    style: TextStyle(
      fontSize: size,
      fontWeight: FontWeight.w600,
      fontFeatures: const [FontFeature.tabularFigures()],
    ),
  );
}

class _Unread extends StatelessWidget {
  const _Unread(this.count);
  final int count;

  @override
  Widget build(BuildContext context) => Container(
    height: 18,
    constraints: const BoxConstraints(minWidth: 18),
    padding: const EdgeInsets.symmetric(horizontal: 5),
    decoration: BoxDecoration(color: Look.accentLight, borderRadius: BorderRadius.circular(9)),
    child: Center(
      widthFactor: 1,
      child: Text(
        '$count',
        style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: Look.onAccent),
      ),
    ),
  );
}

/// Always there: microphone, time and people, and what else is going on.
class IslandSmall extends StatelessWidget {
  const IslandSmall({super.key, required this.status});
  final IslandStatus status;

  @override
  Widget build(BuildContext context) {
    final presenter = status.presenter;
    return Container(
      height: 40,
      padding: const EdgeInsets.fromLTRB(7, 0, 16, 0),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 11,
        children: [
          _Circle(
            size: 26,
            colour: status.mic ? Look.buttonDim : Look.leave,
            child: Icon(status.mic ? Icons.mic : Icons.mic_off, size: 16, color: Colors.white),
          ),
          _Time(status.time),
          Row(
            spacing: 4,
            children: [
              const Icon(Icons.people_alt_outlined, size: 16, color: Look.soft),
              Text('${status.people.length}', style: const TextStyle(color: Look.soft)),
            ],
          ),
          if (status.reconnecting)
            const Text('Reconnecting…', style: TextStyle(color: Look.accentLight))
          else if (presenter != null)
            Row(
              spacing: 6,
              children: [
                Icon(
                  Icons.screen_share_outlined,
                  size: 16,
                  color: status.presenting ? _red : Look.accentLight,
                ),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 170),
                  child: Text(
                    status.presenting ? 'You are sharing' : '$presenter is presenting',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13),
                  ),
                ),
              ],
            ),
          if (status.waiting > 0)
            Text(
              '${status.waiting} waiting',
              style: const TextStyle(fontSize: 13, color: Look.accentLight),
            ),
          if (status.unread > 0) _Unread(status.unread),
        ],
      ),
    );
  }
}

/// For a few seconds, when something happens.
class IslandNews extends StatelessWidget {
  const IslandNews({super.key, required this.time, required this.text});
  final String time;
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 48, maxWidth: 420),
    padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 14,
      children: [
        _Time(time),
        Flexible(
          child: Text(
            text,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14.4, height: 1.35),
          ),
        ),
      ],
    ),
  );
}

Widget _wideButton(String id, String text, Color background, Color colour) => PressArea(
  id: id,
  child: Container(
    height: 38,
    padding: const EdgeInsets.symmetric(horizontal: 18),
    decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(19)),
    child: Center(
      widthFactor: 1,
      child: Text(
        text,
        style: TextStyle(fontWeight: FontWeight.w600, color: colour),
      ),
    ),
  ),
);

/// Someone wants to join (door.dart).
class IslandDoor extends StatelessWidget {
  const IslandDoor({super.key, required this.name});
  final String name;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 13, 14, 13),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 236),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              const Text('wants to join', style: TextStyle(fontSize: 13, color: Look.soft)),
            ],
          ),
        ),
        _wideButton('decline', 'Decline', Look.button, Look.text),
        _wideButton('let-in', 'Let in', Look.accent, Look.onAccent),
      ],
    ),
  );
}

/// The same question as AloneDialog.
class IslandAlone extends StatelessWidget {
  const IslandAlone({super.key, required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 13, 14, 13),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 10,
      children: [
        SizedBox(
          width: 236,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 3,
            children: [
              const Text(
                'Are you still there?',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
              ),
              Text(
                text,
                style: const TextStyle(
                  fontSize: 13,
                  color: Look.soft,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
        _wideButton('leave-now', 'Leave', Look.button, Look.text),
        _wideButton('stay', 'Stay', Look.accent, Look.onAccent),
      ],
    ),
  );
}

/// Everything, while the mouse is on it.
class IslandOpen extends StatelessWidget {
  const IslandOpen({super.key, required this.status, required this.askToLeave, this.waiting});
  final IslandStatus status;
  final bool askToLeave;
  final String? waiting; // who wants to join

  @override
  Widget build(BuildContext context) => Container(
    width: 372,
    padding: const EdgeInsets.fromLTRB(18, 14, 18, 16),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 14,
      children: [
        Row(
          spacing: 10,
          children: [
            _Time(status.time, size: 20),
            Expanded(
              child: status.reconnecting
                  ? const Text('Reconnecting…', style: TextStyle(color: Look.accentLight))
                  : const SizedBox.shrink(),
            ),
            PressArea(
              id: 'off',
              child: Container(
                height: 28,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                child: const Center(
                  widthFactor: 1,
                  child: Text('Turn off', style: TextStyle(fontSize: 12.5, color: Look.muted)),
                ),
              ),
            ),
          ],
        ),
        Column(spacing: 9, children: [for (final p in status.people) _person(p)]),
        _presenting(),
        if (status.message != null) _message(),
        _buttons(),
        if (waiting case final name?) _door(name),
      ],
    ),
  );

  Widget _door(String name) => Row(
    spacing: 8,
    children: [
      Expanded(child: Text('$name is waiting', maxLines: 2, overflow: TextOverflow.ellipsis)),
      _wideButton('decline', 'Decline', Look.button, Look.text),
      _wideButton('let-in', 'Let in', Look.accent, Look.onAccent),
    ],
  );

  Widget _person(IslandPerson p) {
    final signal = p.connection == null ? null : signalLook(p.connection!.strength);
    return Row(
      spacing: 9,
      children: [
        _Circle(size: 10, colour: p.colour),
        Expanded(
          child: Text(
            '${p.name}${p.me ? ' (you)' : ''}',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 14.4, fontWeight: FontWeight.w500),
          ),
        ),
        if (signal != null)
          Row(
            spacing: 4,
            children: [
              Icon(signal.$1, size: 16, color: signal.$2),
              Text(
                p.connection!.speed ?? signal.$3,
                style: const TextStyle(fontSize: 12.5, color: Look.soft),
              ),
            ],
          ),
        Icon(
          p.mic ? Icons.mic : Icons.mic_off,
          size: 17,
          color: !p.mic
              ? _red
              : p.speaking
              ? _green
              : Look.soft,
        ),
      ],
    );
  }

  Widget _presenting() {
    final presenter = status.presenter;
    return Row(
      spacing: 9,
      children: [
        Icon(
          Icons.screen_share_outlined,
          size: 17,
          color: presenter == null
              ? Look.muted
              : status.presenting
              ? _red
              : Look.accentLight,
        ),
        Expanded(
          child: Text(
            presenter == null
                ? 'Nobody is presenting'
                : status.presenting
                ? 'You are sharing your screen${status.cursors ? '' : ', cursors off'}'
                : '$presenter is presenting',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(color: presenter == null ? Look.muted : Look.text),
          ),
        ),
      ],
    );
  }

  Widget _message() {
    final message = status.message!;
    return PressArea(
      id: 'chat',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        decoration: BoxDecoration(
          color: const Color(0x14ffffff),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          spacing: 9,
          children: [
            const Icon(Icons.chat_outlined, size: 16, color: Look.soft),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: '${message.name}  ',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: Color.lerp(message.colour, Colors.white, 0.25),
                      ),
                    ),
                    TextSpan(text: message.text),
                  ],
                ),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 13.6),
              ),
            ),
            if (status.unread > 0) _Unread(status.unread),
          ],
        ),
      ),
    );
  }

  Widget _buttons() => Row(
    mainAxisAlignment: MainAxisAlignment.spaceBetween,
    children: [
      _button(
        'mic',
        status.mic ? 'Mute' : 'Unmute',
        status.mic ? Icons.mic_none : Icons.mic_off,
        status.mic ? null : (Look.off, Look.offDark),
      ),
      _button(
        'camera',
        status.camera ? 'Camera on' : 'Camera off',
        status.camera ? Icons.videocam_outlined : Icons.videocam_off_outlined,
        status.camera ? null : (Look.off, Look.offDark),
      ),
      if (status.presenting) ...[
        _button('stop', 'Stop', Icons.stop_screen_share_outlined, (Look.accent, Look.text)),
        _button(
          'cursors',
          'Cursors',
          Icons.near_me,
          status.cursors ? null : (Look.off, Look.offDark),
        ),
      ],
      _button('open', 'Open', Icons.open_in_full, null),
      _button('leave', askToLeave ? 'Sure?' : 'Leave', askToLeave ? Icons.check : Icons.call_end, (
        Look.leave,
        Look.text,
      )),
    ],
  );

  Widget _button(String id, String label, IconData icon, (Color, Color)? colours) {
    final (background, colour) = colours ?? (Look.button, Look.text);
    return SizedBox(
      width: status.presenting ? 54 : 66,
      child: Column(
        spacing: 5,
        children: [
          PressArea(
            id: id,
            child: Container(
              width: 48,
              height: 42,
              decoration: BoxDecoration(color: background, borderRadius: BorderRadius.circular(14)),
              child: Icon(icon, size: 21, color: colour),
            ),
          ),
          Text(
            label,
            maxLines: 1,
            softWrap: false,
            overflow: TextOverflow.visible,
            style: const TextStyle(fontSize: 11, color: Look.soft),
          ),
        ],
      ),
    );
  }
}
