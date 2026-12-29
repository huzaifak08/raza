import 'dart:math' as math;

import 'api.dart';

const _most = 5; // besides the pinned ones

/// Someone who comes back this soon is in the same meeting, and is offered to rejoin.
const _soon = Duration(minutes: 10);

/// A meeting this person was in. The website keeps the same (src/recentMeetings.ts).
class RecentMeeting {
  const RecentMeeting({
    required this.link,
    this.name = '',
    this.pinned = false,
    required this.at,
    this.lasted = Duration.zero,
    this.people = const [],
  });

  final MeetingLink link;

  /// Given by the person, only on this computer.
  final String name;
  final bool pinned;

  /// When they joined, and for how long they were in it.
  final DateTime at;
  final Duration lasted;
  final List<String> people;

  DateTime get left => at.add(lasted);
  bool isRecent(DateTime now) => now.difference(left) < _soon;

  RecentMeeting copyWith({
    String? name,
    bool? pinned,
    DateTime? at,
    Duration? lasted,
    List<String>? people,
  }) => RecentMeeting(
    link: link,
    name: name ?? this.name,
    pinned: pinned ?? this.pinned,
    at: at ?? this.at,
    lasted: lasted ?? this.lasted,
    people: people ?? this.people,
  );

  static RecentMeeting? read(Object? value) {
    if (value case {
      'link': final String link,
      'name': final String name,
      'pinned': final bool pinned,
      'at': final int at,
      'lasted': final int lasted,
      'people': final List<Object?> people,
    }) {
      final parsed = MeetingLink.parse(link);
      if (parsed == null || at.abs() > 8640000000000000) return null;
      return RecentMeeting(
        link: parsed,
        name: name,
        pinned: pinned,
        at: DateTime.fromMillisecondsSinceEpoch(at),
        lasted: Duration(milliseconds: lasted),
        people: people.whereType<String>().toList(),
      );
    }
    return null;
  }

  Map<String, Object> write() => {
    'link': '$link',
    'name': name,
    'pinned': pinned,
    'at': at.millisecondsSinceEpoch,
    'lasted': lasted.inMilliseconds,
    'people': people,
  };

  String get title => switch (this) {
    _ when name.isNotEmpty => name,
    _ when people.isNotEmpty => 'With ${people.join(', ')}',
    _ => 'Meeting',
  };

  /// The line below the title.
  String details(DateTime now) => [
    _dayAndTime(at, now),
    _lengthText(lasted),
    if (name.isNotEmpty && people.isNotEmpty) people.join(', '),
  ].join(' · ');
}

/// Pinned ones first, then the latest.
List<RecentMeeting> sortMeetings(Iterable<RecentMeeting> list) {
  final latest = list.toList()..sort((a, b) => b.at.compareTo(a.at));
  return [...latest.where((m) => m.pinned), ...latest.where((m) => !m.pinned).take(_most)];
}

/// The list with how a call goes put in it.
List<RecentMeeting> rememberMeeting(
  List<RecentMeeting> list,
  MeetingLink link, {
  required DateTime at,
  required DateTime now,
  required Iterable<String> people,
}) {
  final before = list.where((m) => m.link == link).firstOrNull ?? RecentMeeting(link: link, at: at);
  final lasted = Duration(milliseconds: math.max(0, now.difference(at).inMilliseconds));
  return sortMeetings([
    before.copyWith(at: at, lasted: lasted, people: people.toList()),
    ...list.where((m) => m.link != link),
  ]);
}

/// The meeting someone was in a moment ago, perhaps until the app or the computer crashed.
RecentMeeting? toRejoin(List<RecentMeeting> list, DateTime now) =>
    (list.where((m) => m.isRecent(now)).toList()..sort((a, b) => b.left.compareTo(a.left)))
        .firstOrNull;

const _months = [
  ...['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun'],
  ...['Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
];

/// Like "Today 14:05".
String _dayAndTime(DateTime time, DateTime now) {
  String two(int n) => '$n'.padLeft(2, '0');
  bool sameDay(DateTime day) =>
      time.year == day.year && time.month == day.month && time.day == day.day;
  final day = switch (null) {
    _ when sameDay(now) => 'Today',
    _ when sameDay(DateTime(now.year, now.month, now.day - 1)) => 'Yesterday',
    _ => '${time.day} ${_months[time.month - 1]}',
  };
  return '$day ${two(time.hour)}:${two(time.minute)}';
}

String _lengthText(Duration lasted) => switch (lasted.inMinutes) {
  < 1 => 'under 1 min',
  final minutes && < 60 => '$minutes min',
  final minutes => '${minutes ~/ 60} h ${minutes % 60} min',
};
