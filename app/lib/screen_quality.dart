import 'dart:math';

import 'package:livekit_client/livekit_client.dart';

/// Sharp and smooth on a page that scrolls. A still screen needs far less.
const _best = 4000 * 1000;
const _least = 500 * 1000;

/// Assumed until someone has measured. A picture that starts frozen would keep them from measuring.
const _unknown = 2000.0 * 1000;

/// The website sends a second, smaller copy for viewers on slow internet (src/screenQuality.ts). Here
/// that made about 4 of 10 shares start with 2 to 4 pictures per second for everyone, for half a
/// minute or more. So the app sends one copy, as fast as the slowest viewer can receive: with more
/// than that, their picture freezes.
VideoPublishOptions screenQuality(int bitrate) => VideoPublishOptions(
  simulcast: false,
  screenShareEncoding: VideoEncoding(maxFramerate: 15, maxBitrate: bitrate),
);

/// Bits per second for the shared screen. [speeds] are what the viewers' browsers measured, in
/// megabits per second (src/connection.ts), or null for someone who has not measured yet. [now] is
/// what is being sent already: it was in the way of the measurement, though a still screen sends less.
int screenBitrate(Iterable<double?> speeds, {int now = 0}) {
  if (speeds.isEmpty) return _best;
  final slowest = speeds
      .map((speed) => speed == null ? _unknown : speed * 1000 * 1000 + now / 2)
      .reduce(min);
  return (slowest * 0.7).round().clamp(_least, _best);
}
