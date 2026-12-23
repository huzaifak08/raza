import 'dart:io' show Platform;
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show DesktopCapturerSource, SourceType, desktopCapturer;
import 'package:livekit_client/livekit_client.dart';

import 'api.dart';
import 'cursors.dart';
import 'pointing.dart';

/// Must stay the same as COLOURS in src/media.ts.
const _colours = ['#e5484d', '#0b8bd9', '#2b9a66', '#c2570c', '#8e4ec6'];
const _noColour = '#6b7280';

/// Must stay the same as src/screenQuality.ts, which explains the numbers. Windows does not tell
/// LiveKit the size of the screen, so it assumes 1920x1080: 960x540 means half of the real size.
const _screenQuality = VideoPublishOptions(
  screenShareEncoding: VideoEncoding(maxFramerate: 15, maxBitrate: 4000 * 1000),
  screenShareSimulcastLayers: [
    VideoParameters(
      dimensions: VideoDimensions(960, 540),
      encoding: VideoEncoding(maxFramerate: 12, maxBitrate: 700 * 1000),
    ),
  ],
);

/// One call: joining, sharing a screen, and passing the team's cursors on to Windows.
final _try = (Platform.environment['RAZA_TRY'] ?? '').split('-');

class Meeting extends ChangeNotifier {
  Meeting({this.cursorsInVideo = false, this.log});

  /// Only for the automatic test: lets the viewers' video show the cursors.
  final bool cursorsInVideo;
  final void Function(Map<String, Object?> event)? log;

  late final Room _room = Room(
    roomOptions: RoomOptions(
      adaptiveStream: true, // nobody's video is shown here yet, so none is downloaded
      dynacast: !_try.contains('always') && !_try.contains('q3'),
      defaultScreenShareCaptureOptions: const ScreenShareCaptureOptions(maxFrameRate: 15),
    ),
  );
  final Cursors _cursors = Cursors();
  late final EventsListener<RoomEvent> _events = _room.createListener();
  LocalTrackPublication? _shared;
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
    _pickColour();
    log?.call({'event': 'joined'});
  }

  void _listen() {
    _events
      ..on<DataReceivedEvent>(_onData)
      ..on<ParticipantConnectedEvent>((_) => _pickColour())
      ..on<ParticipantAttributesChanged>((_) => _pickColour())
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
      if (_try.contains('wait')) await Future<void>.delayed(const Duration(seconds: 10));
      _shared = await _me!.publishVideoTrack(
        track,
        publishOptions: _try.contains('single')
            ? const VideoPublishOptions(
                simulcast: false,
                screenShareEncoding: VideoEncoding(maxFramerate: 15, maxBitrate: 4000 * 1000),
              )
            : _screenQuality,
      );
      if (_try.contains('late')) await Future<void>.delayed(const Duration(seconds: 2));
      if (!_try.contains('none')) await _encodeSimply(track);
      if (log != null) unawaited(_diagnose(track));
      unawaited(_later(track));
      log?.call({'event': 'sharing', 'screen': screen.id, 'hiddenFromVideo': hidden});
    } catch (error) {
      log?.call({'event': 'share-failed', 'error': '$error'});
      await track?.stop();
      await _cursors.stop();
      throw const RazaException('Could not share your screen.');
    }
  });

  Future<void> _diagnose(LocalVideoTrack track) async {
    while (sharing) {
      await Future<void>.delayed(const Duration(seconds: 1));
      final o = <String, Object?>{'event': 'stats'};
      for (final r in await track.sender?.getStats() ?? const []) {
        if (r.type == 'candidate-pair' && r.values['availableOutgoingBitrate'] != null) {
          o['avail'] = r.values['availableOutgoingBitrate'];
        }
        if (r.type == 'remote-inbound-rtp') o['lost${r.values['ssrc']}'] = r.values['packetsLost'];
        if (r.type == 'outbound-rtp') {
          o[r.values['rid'] ?? 'x'] = [
            for (final k in [
              'targetBitrate',
              'framesPerSecond',
              'framesEncoded',
              'keyFramesEncoded',
              'pliCount',
              'qpSum',
              'bytesSent',
              'active',
              'retransmittedPacketsSent',
              'qualityLimitationReason',
            ])
              r.values[k],
          ];
        }
      }
      log?.call(o);
    }
  }

  Future<void> _later(LocalVideoTrack track) async {
    final sender = track.sender!;
    if (_try.contains('q3')) {
      await Future<void>.delayed(const Duration(seconds: 3));
      if (!sharing) return;
      final p = sender.parameters;
      for (final e in p.encodings!) {
        e.ssrc = null;
        e.active = true;
      }
      log?.call({'event': 'small-on', 'done': await sender.setParameters(p)});
    }
    if (_try.contains('probe')) {
      for (var i = 0; i < 10 && sharing; i++) {
        await Future<void>.delayed(const Duration(seconds: 2));
        if (!sharing) return;
        final p = sender.parameters;
        for (final e in p.encodings!) {
          e.ssrc = null;
        }
        p.encodings!.last.maxBitrate = i.isEven ? 4100 * 1000 : 4000 * 1000;
        await sender.setParameters(p);
      }
    }
  }

  /// Turns off the layered mode, which LiveKit has no option for.
  Future<void> _encodeSimply(LocalVideoTrack track) async {
    final sender = track.sender;
    if (sender == null) return;
    final parameters = sender.parameters;
    for (final encoding in parameters.encodings ?? const []) {
      encoding.scalabilityMode = 'L1T1';
      // Out of date since the call was set up, and WebRTC refuses all changes if this one differs.
      encoding.ssrc = null;
    }
    if (_try.contains('q3')) parameters.encodings!.first.active = false;
    if (!await sender.setParameters(parameters)) log?.call({'event': 'encoding-refused'});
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
