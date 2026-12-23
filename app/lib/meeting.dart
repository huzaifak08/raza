import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show DesktopCapturerSource, SourceType, desktopCapturer;
import 'package:livekit_client/livekit_client.dart';

import 'api.dart';
import 'cursors.dart';
import 'pointing.dart';
import 'screen_quality.dart';

/// Must stay the same as COLOURS in src/media.ts.
const _colours = ['#e5484d', '#0b8bd9', '#2b9a66', '#c2570c', '#8e4ec6'];
const _noColour = '#6b7280';

/// At first WebRTC finds out how fast the connection is. Allowed more in the middle of that, it stays
/// slow for a long time.
const _settled = Duration(seconds: 2);

/// One call: joining, sharing a screen, and passing the team's cursors on to Windows.
class Meeting extends ChangeNotifier {
  Meeting({this.cursorsInVideo = false, this.log});

  /// Only for the automatic test: lets the viewers' video show the cursors.
  final bool cursorsInVideo;
  final void Function(Map<String, Object?> event)? log;

  final Room _room = Room(
    roomOptions: const RoomOptions(
      adaptiveStream: true, // nobody's video is shown here yet, so none is downloaded
      dynacast: true,
      defaultScreenShareCaptureOptions: ScreenShareCaptureOptions(maxFrameRate: 15),
    ),
  );
  final Cursors _cursors = Cursors();
  late final EventsListener<RoomEvent> _events = _room.createListener();
  LocalTrackPublication? _shared;
  int _bitrate = 0;
  Stopwatch _sharingFor = Stopwatch();
  bool _guessed = false; // _bitrate, because somebody's speed was not known yet
  bool _busy = false;
  String? _colour;

  /// Set when the call is over.
  String? endedBecause;

  bool get sharing => _shared != null;
  bool get busy => _busy;
  LocalParticipant? get _me => _room.localParticipant;
  bool get micOn => _me?.isMicrophoneEnabled() ?? false;
  bool get cursorsOn => _me?.attributes['cursors'] != 'off';
  List<Participant> get people => [?_me, ..._room.remoteParticipants.values];

  Future<void> join(MeetingLink link, String name) async {
    final pass = await joinMeeting(link, name);
    _listen();
    try {
      await _room.connect(pass.url, pass.token);
    } on Exception catch (error) {
      log?.call({'event': 'connect-failed', 'error': '$error'});
      throw const RazaException(
        'Could not join. The meeting may be full (3 people at most), or your connection dropped.',
      );
    }
    unawaited(_set({'app': 'windows'}));
    _pickColour();
    log?.call({'event': 'joined'});
  }

  void _listen() {
    _events
      ..on<DataReceivedEvent>(_onData)
      ..on<ParticipantConnectedEvent>((_) => _pickColour())
      ..on<ParticipantAttributesChanged>((event) {
        _pickColour();
        if (event.attributes.containsKey('speed')) unawaited(_adjust());
      })
      ..on<ParticipantDisconnectedEvent>((event) {
        if (sharing) unawaited(_cursors.leave(event.participant.identity));
        notifyListeners();
      })
      ..on<TrackMutedEvent>((_) => notifyListeners())
      ..on<TrackUnmutedEvent>((_) => notifyListeners())
      ..on<RoomDisconnectedEvent>((event) {
        _shared = null;
        unawaited(_cursors.stop());
        endedBecause = event.reason == DisconnectReason.clientInitiated
            ? 'You left the meeting.'
            : 'You lost connection to the meeting.';
        notifyListeners();
      });
  }

  void _onData(DataReceivedEvent event) {
    final from = event.participant;
    if (event.topic != pointingTopic || from == null || !sharing || !cursorsOn) return;
    final pointing = Pointing.read(event.data);
    if (pointing == null) return;
    log?.call({'event': 'pointing', 'type': pointing.type.name, 'x': pointing.x, 'y': pointing.y});
    unawaited(_draw(from, pointing));
  }

  Future<void> _draw(RemoteParticipant from, Pointing pointing) async {
    await _cursors.point(from.identity, from.name, _colourOf(from), pointing);
    final log = this.log;
    if (log == null || pointing.type != PointingType.ping) return;
    await Future<void>.delayed(const Duration(milliseconds: 200));
    log({'event': 'probe', ...?(await _cursors.probe(from.identity))?.cast<String, Object?>()});
  }

  static int _colourOf(Participant person) {
    final given = person.attributes['colour'];
    return int.parse((_colours.contains(given) ? given! : _noColour).substring(1), radix: 16);
  }

  static int colourOf(Participant person) => 0xff000000 | _colourOf(person);

  /// Picks a colour nobody else has. If two people pick the same one, the higher identity moves.
  void _pickColour() {
    final me = _me;
    if (me == null) return;
    final others = _room.remoteParticipants.values;
    final clash = others.any(
      (p) => p.attributes['colour'] == _colour && p.identity.compareTo(me.identity) < 0,
    );
    if (_colour == null || clash) {
      _colour = _colours.firstWhere(
        (c) => others.every((p) => p.attributes['colour'] != c),
        orElse: () => _colours.first,
      );
      unawaited(_set({'colour': _colour!}));
    }
    for (final p in others) {
      log?.call({'event': 'person', 'name': p.name, 'colour': _colourOf(p)});
    }
    notifyListeners();
  }

  /// Everyone in the call can read these.
  Future<void> _set(Map<String, String> attributes) async {
    try {
      await _me?.setAttributes(attributes);
    } on Exception catch (error) {
      log?.call({'event': 'attributes-failed', 'error': '$error'});
    }
  }

  Future<List<DesktopCapturerSource>> screens() =>
      desktopCapturer.getSources(types: [SourceType.Screen]);

  Future<void> share(DesktopCapturerSource screen) => _whileBusy(() async {
    if (_room.remoteParticipants.values.any((p) => p.isScreenShareEnabled())) {
      throw const RazaException('Someone else is sharing already.');
    }
    LocalVideoTrack? track;
    try {
      final hidden = await _cursors.start(int.parse(screen.id), inVideo: cursorsInVideo);
      // The same attributes as on the website. "overlay" is the part of the picture where the
      // cursors are in the video already.
      await _set({'cursors': 'on', 'overlay': hidden ? 'off' : '0,0,1,1'});
      track = await LocalVideoTrack.createScreenShareTrack(
        ScreenShareCaptureOptions(sourceId: screen.id, maxFrameRate: 15),
      );
      _bitrate = screenBitrate(_speeds);
      _guessed = _speeds.contains(null);
      _shared = await _me!.publishVideoTrack(track, publishOptions: screenQuality(_bitrate));
      log?.call({
        'event': 'sharing',
        'screen': screen.id,
        'hiddenFromVideo': hidden,
        'bitrate': _bitrate,
      });
      _sharingFor = Stopwatch()..start();
      await _adjust(first: true);
      Timer(_settled, _adjust);
    } catch (error) {
      log?.call({'event': 'share-failed', 'error': '$error'});
      await track?.stop();
      await _cursors.stop();
      throw const RazaException('Could not share your screen.');
    }
  });

  /// What the viewers can download, in megabits per second. This app does not show the screens of
  /// others yet, so its users do not count.
  List<double?> get _speeds => [
    for (final p in _room.remoteParticipants.values)
      if (p.attributes['app'] == null) double.tryParse(p.attributes['speed'] ?? '')?.clamp(0, 50),
  ];

  /// Sends less if a viewer turns out to be slower. Sends more only once the last one has measured
  /// for the first time: later speeds, measured while the screen is still, say too little about what
  /// happens when it moves.
  ///
  /// The [first] time, right after sharing started, repeats LiveKit's request to keep the full size,
  /// which WebRTC refused for the reasons below.
  Future<void> _adjust({bool first = false}) async {
    final sender = _shared?.track?.sender;
    if (sender == null) return;
    final speeds = _speeds;
    final bitrate = screenBitrate(speeds, now: _bitrate);
    final mayGrow = _guessed && !speeds.contains(null) && _sharingFor.elapsed >= _settled;
    if (bitrate < _bitrate || bitrate > _bitrate && mayGrow) {
      _guessed = speeds.contains(null);
      _bitrate = bitrate;
    } else if (!first) {
      return;
    }
    final parameters = sender.parameters;
    for (final encoding in parameters.encodings ?? const []) {
      encoding.maxBitrate = _bitrate;
      // WebRTC refuses all changes because of these two: out of date since the call was set up, and
      // empty instead of missing.
      encoding.ssrc = null;
      if (encoding.scalabilityMode?.isEmpty ?? false) encoding.scalabilityMode = null;
    }
    final done = await sender.setParameters(parameters);
    log?.call({'event': 'bitrate', 'bitrate': _bitrate, 'done': done});
  }

  Future<void> stopSharing() => _whileBusy(() async {
    final shared = _shared;
    _shared = null;
    await _cursors.stop();
    if (shared != null) await _me?.removePublishedTrack(shared.sid);
    await _set({'overlay': 'off'});
    log?.call({'event': 'stopped'});
  });

  Future<void> toggleCursors() => _whileBusy(() async {
    final on = !cursorsOn;
    await _set({'cursors': on ? 'on' : 'off'});
    if (!on) {
      for (final id in _room.remoteParticipants.values.map((p) => p.identity)) {
        await _cursors.leave(id);
      }
    }
  });

  Future<void> toggleMic() => _whileBusy(() async {
    try {
      await _me?.setMicrophoneEnabled(!micOn);
    } on Exception {
      throw const RazaException('Could not start your microphone.');
    }
  });

  Future<void> _whileBusy(Future<void> Function() action) async {
    if (_busy) return;
    _busy = true;
    notifyListeners();
    try {
      await action();
    } finally {
      _busy = false;
      if (endedBecause == null) notifyListeners();
    }
  }

  Future<void> leave() async {
    await _cursors.stop();
    await _room.disconnect();
  }

  Future<void> close() async {
    await _events.dispose();
    await _room.dispose();
    dispose();
  }
}
