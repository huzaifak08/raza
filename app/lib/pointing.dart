import 'dart:convert';

/// Must stay the same as src/pointing.ts, because website and app users share a call.
const pointingTopic = 'pointing';

enum PointingType { move, ping, leave }

/// Where someone points: fractions (0 to 1) of the shared picture, so they fit every screen size.
class Pointing {
  const Pointing(this.type, [this.x = 0, this.y = 0]);

  final PointingType type;
  final double x;
  final double y;

  /// Returns null for anything that is not a valid message.
  static Pointing? read(List<int> payload) {
    final Object? message;
    try {
      message = jsonDecode(utf8.decode(payload));
    } on FormatException {
      return null;
    }
    if (message is! Map) return null;
    if (message['type'] == 'leave') return const Pointing(PointingType.leave);
    final type = switch (message['type']) {
      'move' => PointingType.move,
      'ping' => PointingType.ping,
      _ => null,
    };
    final x = message['x'], y = message['y'];
    if (type == null || !_inPicture(x) || !_inPicture(y)) return null;
    return Pointing(type, (x as num).toDouble(), (y as num).toDouble());
  }

  List<int> write() => utf8.encode(
    jsonEncode({
      'type': type.name,
      if (type != PointingType.leave) ...{'x': x, 'y': y},
    }),
  );

  static bool _inPicture(Object? n) => n is num && n >= 0 && n <= 1;
}
