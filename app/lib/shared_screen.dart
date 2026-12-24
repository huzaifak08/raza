import 'dart:async';

import 'package:flutter_webrtc/flutter_webrtc.dart' show RTCVideoRenderer;
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import 'meeting.dart';
import 'pointing.dart';

const _sendEvery = Duration(milliseconds: 40);
const _idleAfter = Duration(seconds: 3);
const _pingLasts = Duration(milliseconds: 1200);

/// Someone else's shared screen, with everyone's cursors. Like src/SharedScreen.tsx.
class SharedScreen extends StatefulWidget {
  const SharedScreen({
    super.key,
    required this.meeting,
    required this.presenter,
    required this.track,
  });

  final Meeting meeting;
  final Participant presenter;
  final VideoTrack track;

  @override
  State<SharedScreen> createState() => _SharedScreenState();
}

class _SharedScreenState extends State<SharedScreen> {
  final _renderer = RTCVideoRenderer();
  bool _ready = false;
  double? _ratio;

  @override
  void initState() {
    super.initState();
    _renderer.addListener(_onVideo);
    unawaited(
      _renderer.initialize().then((_) {
        if (mounted) setState(() => _ready = true);
      }),
    );
  }

  void _onVideo() {
    final size = _renderer.value;
    if (!mounted || size.width <= 0 || size.height <= 0) return;
    if (size.aspectRatio == _ratio) return;
    setState(() => _ratio = size.aspectRatio);
    widget.meeting.log?.call({'event': 'watching', 'width': size.width, 'height': size.height});
  }

  @override
  void dispose() {
    _renderer.removeListener(_onVideo);
    // After the picture below has let go of it.
    Future(_renderer.dispose);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Center(
    // The box has exactly the shape of the picture, so its edges are the picture's edges.
    child: AspectRatio(
      aspectRatio: _ratio ?? 16 / 9,
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_ready)
            VideoTrackRenderer(widget.track, cachedRenderer: _renderer, fit: VideoViewFit.cover),
          if (widget.presenter.attributes['cursors'] != 'off')
            _Cursors(meeting: widget.meeting, presenter: widget.presenter),
        ],
      ),
    ),
  );
}

/// The part of the presenter's picture that already contains the cursors, if any. Written by the
/// extension and by this app, as "x,y,width,height".
Rect? overlayOf(String? attribute) {
  final n = (attribute ?? '').split(',').map(double.tryParse).nonNulls.toList();
  return n.length == 4 && n.every((n) => n.isFinite) ? Rect.fromLTWH(n[0], n[1], n[2], n[3]) : null;
}

class _Cursor {
  _Cursor(this.x, this.y, this.idle);
  final double x;
  final double y;

  /// Hides it after a while.
  final Timer idle;
}

class _Cursors extends StatefulWidget {
  const _Cursors({required this.meeting, required this.presenter});
  final Meeting meeting;
  final Participant presenter;

  @override
  State<_Cursors> createState() => _CursorsState();
}

class _CursorsState extends State<_Cursors> {
  final Map<String, _Cursor> _cursors = {};
  final List<({Object key, Color colour, double x, double y})> _pings = [];
  late final StreamSubscription<Object?> _others;
  Pointing? _pending;
  Timer? _sending;

  @override
  void initState() {
    super.initState();
    _others = widget.meeting.pointings.listen((event) {
      final (:from, :pointing) = event;
      if (pointing.type == PointingType.leave) return _remove(from.identity);
      _cursors[from.identity]?.idle.cancel();
      setState(() {
        _cursors[from.identity] = _Cursor(
          pointing.x,
          pointing.y,
          Timer(_idleAfter, () => setState(() {})),
        );
      });
      widget.meeting.log?.call({'event': 'drawn', 'x': pointing.x, 'y': pointing.y});
      if (pointing.type == PointingType.ping) _ping(from, pointing);
    });
  }

  @override
  void dispose() {
    unawaited(_others.cancel());
    _sending?.cancel();
    for (final cursor in _cursors.values) {
      cursor.idle.cancel();
    }
    super.dispose();
  }

  void _remove(String identity) {
    final cursor = _cursors.remove(identity);
    if (cursor == null) return;
    cursor.idle.cancel();
    setState(() {});
  }

  void _ping(Participant from, Pointing at) {
    final key = Object();
    setState(() {
      if (_pings.length > 20) _pings.removeAt(0);
      _pings.add((key: key, colour: Meeting.colourOf(from), x: at.x, y: at.y));
    });
    Timer(_pingLasts, () {
      if (mounted) setState(() => _pings.removeWhere((ping) => ping.key == key));
    });
  }

  Pointing _at(PointingType type, Offset position, Size size) {
    double fraction(double n) => (n.clamp(0, 1) * 1e4).round() / 1e4;
    return Pointing(type, fraction(position.dx / size.width), fraction(position.dy / size.height));
  }

  /// Sends at most 25 times a second, and always sends the final resting position.
  void _move(Pointing to) {
    _pending = to;
    if (_sending == null) _flush();
  }

  void _flush() {
    _sending = null;
    final pending = _pending;
    if (pending == null) return;
    widget.meeting.point(pending);
    _pending = null;
    _sending = Timer(_sendEvery, _flush);
  }

  void _leave() {
    _sending?.cancel();
    _sending = null;
    _pending = null;
    widget.meeting.point(const Pointing(PointingType.leave));
  }

  @override
  Widget build(BuildContext context) {
    final drawn = overlayOf(widget.presenter.attributes['overlay']);
    // Where the presenter draws the cursors, they are in the video already.
    bool inVideo(double x, double y) =>
        drawn != null && x >= drawn.left && x <= drawn.right && y >= drawn.top && y <= drawn.bottom;
    final people = {for (final p in widget.meeting.people) p.identity: p};
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        return MouseRegion(
          onHover: (event) => _move(_at(PointingType.move, event.localPosition, size)),
          onExit: (_) => _leave(),
          child: Listener(
            onPointerMove: (event) => _move(_at(PointingType.move, event.localPosition, size)),
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTapUp: (details) {
                final ping = _at(PointingType.ping, details.localPosition, size);
                widget.meeting.point(ping);
                final me = widget.meeting.people.first;
                _ping(me, ping);
              },
              child: ClipRect(
                child: Stack(
                  children: [
                    for (final ping in _pings)
                      if (!inVideo(ping.x, ping.y))
                        Positioned(
                          key: ValueKey(ping.key),
                          left: ping.x * size.width - 32,
                          top: ping.y * size.height - 32,
                          child: _Ping(colour: ping.colour),
                        ),
                    for (final MapEntry(key: identity, value: cursor) in _cursors.entries)
                      if (people[identity] case final person? when !inVideo(cursor.x, cursor.y))
                        AnimatedPositioned(
                          key: ValueKey(identity),
                          duration: const Duration(milliseconds: 60),
                          left: cursor.x * size.width - 1,
                          top: cursor.y * size.height - 1,
                          child: IgnorePointer(
                            child: AnimatedOpacity(
                              opacity: cursor.idle.isActive ? 1 : 0,
                              duration: const Duration(milliseconds: 300),
                              child: _Arrow(name: person.name, colour: Meeting.colourOf(person)),
                            ),
                          ),
                        ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Arrow extends StatelessWidget {
  const _Arrow({required this.name, required this.colour});
  final String name;
  final Color colour;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _ArrowPainter(colour),
    child: Padding(
      padding: const EdgeInsets.only(left: 14, top: 18),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(color: colour, borderRadius: BorderRadius.circular(6)),
        child: Text(name, maxLines: 1, style: const TextStyle(fontSize: 12.8, color: Colors.white)),
      ),
    ),
  );
}

class _ArrowPainter extends CustomPainter {
  const _ArrowPainter(this.colour);
  final Color colour;

  @override
  void paint(Canvas canvas, Size size) {
    final path = Path()
      ..addPolygon(const [
        Offset(1, 1),
        Offset(1, 18),
        Offset(5.6, 13.8),
        Offset(8.7, 21),
        Offset(11.9, 19.6),
        Offset(8.9, 12.8),
        Offset(16, 12.8),
      ], true);
    canvas
      ..drawPath(path, Paint()..color = colour)
      ..drawPath(
        path,
        Paint()
          ..color = Colors.white
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5,
      );
  }

  @override
  bool shouldRepaint(_ArrowPainter old) => old.colour != colour;
}

/// A ring that grows and fades, twice.
class _Ping extends StatelessWidget {
  const _Ping({required this.colour});
  final Color colour;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: TweenAnimationBuilder(
      tween: Tween<double>(begin: 0, end: 2),
      duration: _pingLasts,
      builder: (context, time, _) {
        final part = time >= 2 ? 1.0 : Curves.easeOut.transform(time % 1);
        return Opacity(
          opacity: 1 - part,
          child: Transform.scale(
            scale: 0.1 + 0.9 * part,
            child: Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: colour, width: 4),
              ),
            ),
          ),
        );
      },
    ),
  );
}
