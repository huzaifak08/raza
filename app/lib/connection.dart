import 'dart:async';
import 'dart:math';

import 'package:http/http.dart' as http;
import 'package:livekit_client/livekit_client.dart' show ConnectionQuality;

// The same as on the website (src/connection.ts): each person times a small download from our own
// site and shares the result. How steady the connection is comes from LiveKit, all the time.

/// Later tests are smaller, so that a long call does not use up anyone's data.
const _firstSize = 2000000;
const _nextSize = 500000;

/// Long enough to be useful, short enough not to disturb the call.
const _stopAfter = Duration(seconds: 2);

/// The file is too small to tell faster ones apart.
const _fastest = 50.0;

/// Megabits per second that arrive here, or null if it could not be measured. [before] is the last
/// result: a small test is less exact, so one odd result should not make the number jump.
Future<double?> measureSpeed(Uri server, {double? before}) async {
  final size = before == null ? _firstSize : _nextSize;
  final speed = await _measure(server, size);
  return speed == null || before == null ? speed : (before + speed) / 2;
}

Future<double?> _measure(Uri server, int size) async {
  final client = http.Client();
  final clock = Stopwatch()..start();
  final samples = <({int micros, int bytes})>[];
  final timer = Timer(_stopAfter, client.close);
  try {
    final request = http.Request('GET', server.replace(path: '/speed.bin'))
      ..headers['Range'] = 'bytes=0-${size - 1}';
    final response = await client.send(request);
    if (response.statusCode ~/ 100 != 2) return null;
    var bytes = 0;
    await for (final chunk in response.stream) {
      bytes += chunk.length;
      samples.add((micros: clock.elapsedMicroseconds, bytes: bytes));
    }
  } on Exception {
    // Out of time or offline. What arrived until now still counts.
  } finally {
    timer.cancel();
    client.close();
  }
  return speedOf(samples, size);
}

/// [samples] are how many bytes had arrived after how many microseconds.
double? speedOf(List<({int micros, int bytes})> samples, int size) {
  if (samples.isEmpty || samples.last.bytes < 20000) return null;
  final first = samples.first, last = samples.last;
  // Downloads start slowly, so leave out the beginning.
  final from = samples.firstWhere(
    (s) => s.micros >= first.micros + (last.micros - first.micros) / 4,
  );
  final micros = last.micros - from.micros;
  if (micros < 10000) return last.bytes >= size ? _fastest : null;
  return min(_fastest, (last.bytes - from.bytes) * 8 / micros);
}

enum Strength { weak, normal, strong }

/// What to show for someone, or null if nothing is known yet. [attribute] is the speed they shared.
({Strength strength, String? speed})? connectionOf(ConnectionQuality quality, String? attribute) {
  final number = double.tryParse(attribute ?? '');
  final mbps = number != null && number >= 0 && number <= _fastest ? number : null;
  final steady = switch (quality) {
    ConnectionQuality.lost || ConnectionQuality.poor => 1,
    ConnectionQuality.good => 2,
    ConnectionQuality.excellent => 3,
    ConnectionQuality.unknown => null,
  };
  if (steady == null && mbps == null) return null;
  // Video needs a few megabits, however steady the connection is.
  final enough = mbps == null || mbps >= 5
      ? 3
      : mbps >= 1.5
      ? 2
      : 1;
  final speed = switch (mbps) {
    null => null,
    >= _fastest => '50+ Mbps',
    < 10 => '${mbps.toStringAsFixed(1)} Mbps',
    _ => '${mbps.round()} Mbps',
  };
  return (strength: Strength.values[min(steady ?? 3, enough) - 1], speed: speed);
}
