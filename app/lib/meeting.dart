import 'dart:async';
import 'dart:convert';

import 'package:flutter/widgets.dart'
    show AppLifecycleState, ChangeNotifier, Color, ValueNotifier, WidgetsBinding;
import 'package:flutter_webrtc/flutter_webrtc.dart'
    show DesktopCapturerSource, SourceType, desktopCapturer;
import 'package:livekit_client/livekit_client.dart' hide ChatMessage;

import 'alone.dart';
import 'api.dart';
import 'chat.dart';
import 'chat_files.dart';
import 'chat_sync.dart';
import 'connection.dart';
import 'cursors.dart';
import 'door.dart';
import 'pointing.dart';
import 'screen_quality.dart';
import 'theme.dart';
import 'upload_speed.dart';
import 'window.dart';

/// At first WebRTC finds out how fast the connection is. Allowed more in the middle of that, it stays
/// slow for a long time.
const _settled = Duration(seconds: 2);

// When to measure this person's internet speed, as on the website (src/connection.ts).
const _firstSpeedAfter = Duration(seconds: 3); // joining itself needs the connection
const _speedEvery = Duration(minutes: 1);
const _speedNotSoonerThan = Duration(seconds: 30);

/// What was chosen before joining.
typedef Choices = ({
  String name,
  bool mic,
  bool camera,
  String micId,
  String cameraId,
  String speakerId,
});

/// One call: joining, devices, sharing a screen, and passing the team's cursors on to Windows.
class Meeting extends ChangeNotifier {
  Meeting({this.cursorsInVideo = false, this.log, this.onSound});

  /// Only for the automatic test: lets the viewers' video show the cursors.
  final bool cursorsInVideo;
  final void Function(Map<String, Object?> event)? log;
  final void Function(CallSound sound)? onSound;

  final Room _room = createRoom(
    const RoomOptions(
      adaptiveStream: true,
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
  String _cameraId = '';
  late final MeetingLink link;
  Timer? _speedTimer;
  Stopwatch? _speedMeasured;
  final _pointings = StreamController<({RemoteParticipant from, Pointing pointing})>.broadcast();

  /// How far the server's clock is ahead of this computer's.
  Duration _ahead = Duration.zero;

  late final Chat chat = Chat(
    send: _sendChat,
    sendFile: _sendFile,
    fetch: (m) => _files.fetch(m),
    log: log,
  );
  late final ChatSync _files = ChatSync(_room, chat, onFile: _receive, log: log);

  /// A problem to show for a moment.
  final ValueNotifier<String?> notice = ValueNotifier(null);

  /// The people who want to join.
  late final Door door = Door(
    answer: (id, {required ok}) => answerPerson(link, id, ok: ok),
    onNew: (name) {
      log?.call({'event': 'door', 'name': name});
      onSound?.call(CallSound.message);
    },
    onError: (message) => notice.value = message,
  );

  /// Asks someone who may have forgotten to leave.
  late final Alone alone = Alone(({required byItself}) => leave(aloneTooLong: byItself));
  bool _aloneTooLong = false;

  /// Whether Ctrl+Alt+M works, because no other app uses it.
  bool muteShortcut = false;

  /// Set when the call is over.
  String? endedBecause;

  bool get sharing => _shared != null;
  bool get busy => _busy;
  LocalParticipant? get _me => _room.localParticipant;
  bool get micOn => _me?.isMicrophoneEnabled() ?? false;
  bool get cursorsOn => _me?.attributes['cursors'] != 'off';
  bool get cameraOn => _me?.isCameraEnabled() ?? false;
  bool get reconnecting => _room.connectionState != ConnectionState.connected;
  bool isMe(Participant person) => person is LocalParticipant;

  /// Where the others point on the screen that is being shown here.
  Stream<({RemoteParticipant from, Pointing pointing})> get pointings => _pointings.stream;

  List<Participant> get people => [
    ?_me,
    ..._room.remoteParticipants.values.toList()..sort((a, b) => a.joinedAt.compareTo(b.joinedAt)),
  ];

  /// Two people can press Share at the same moment. Everyone then agrees on the lowest identity.
  Participant? get presenter {
    final sharing = [
      for (final p in people)
        if (p is LocalParticipant ? _shared != null : screenOf(p) != null) p,
    ]..sort((a, b) => a.identity.compareTo(b.identity));
    return sharing.firstOrNull;
  }

  static VideoTrack? _video(Participant person, TrackSource source) {
    final publication = person.getTrackPublicationBySource(source);
    final track = publication?.track;
    return publication == null || publication.muted || track is! VideoTrack ? null : track;
  }

  static VideoTrack? screenOf(Participant person) => _video(person, TrackSource.screenShareVideo);
  static VideoTrack? cameraOf(Participant person) => _video(person, TrackSource.camera);

  Future<void> join(MeetingLink link, Choices choices, Waiting waiting) async {
    final pass = await joinMeeting(link, choices.name, waiting);
    this.link = pass.pass.isEmpty ? link : MeetingLink(link.server, link.meeting, pass: pass.pass);
    _listen();
    _files; // listens from now on
    try {
      await _room.connect(pass.url, pass.token);
    } on Exception catch (error) {
      log?.call({'event': 'connect-failed', 'error': '$error'});
      throw const RazaException(
        'Could not join. The meeting may be full (3 people at most), or your connection dropped.',
      );
    }
    _ahead = (_me?.joinedAt ?? DateTime.now()).difference(DateTime.now());
    _pickColour();
    _speedTimer = Timer(_firstSpeedAfter, () {
      unawaited(_measureSpeed());
      _speedTimer = Timer.periodic(_speedEvery, (_) => _measureSpeed());
    });
    log?.call({'event': 'joined'});
    alone.update(alone: people.length <= 1);
    _cameraId = choices.cameraId;
    unawaited(AppWindow.keepAwake(true));
    unawaited(_startDevices(choices));
    unawaited(_startShortcut());
    unawaited(_files.askHistory());
  }

  Future<void> _startShortcut() async {
    muteShortcut = await AppWindow.muteShortcut(() {
      log?.call({'event': 'mute-shortcut'});
      unawaited(toggleMic());
    });
    log?.call({'event': 'shortcut', 'works': muteShortcut});
    _changed();
  }

  Future<void> _startDevices(Choices choices) async {
    if (choices.speakerId.isNotEmpty) await chooseSpeaker(choices.speakerId);
    if (choices.micId.isNotEmpty) await chooseMic(choices.micId);
    if (choices.mic) await toggleMic();
    if (choices.camera) await toggleCamera();
  }

  void _listen() {
    _events
      ..on<DataReceivedEvent>(_onData)
      ..on<ParticipantConnectedEvent>((event) {
        _pickColour();
        // Also comes for the people who were here before.
        final mine = _me?.joinedAt;
        if (mine != null && event.participant.joinedAt.isAfter(mine)) onSound?.call(CallSound.join);
      })
      ..on<ParticipantAttributesChanged>((event) {
        _pickColour();
        if (event.attributes.containsKey('speed')) unawaited(_adjust());
      })
      ..on<ParticipantDisconnectedEvent>((event) {
        final from = event.participant;
        if (!reconnecting) onSound?.call(CallSound.leave);
        if (sharing) unawaited(_cursors.leave(from.identity));
        _pointings.add((from: from, pointing: const Pointing(PointingType.leave)));
      })
      ..on<RoomReconnectedEvent>((_) => _measureSpeed()) // perhaps on another network now
      ..on<RoomDisconnectedEvent>((event) {
        _shared = null;
        _speedTimer?.cancel();
        unawaited(AppWindow.muteShortcut(null));
        unawaited(_cursors.stop());
        unawaited(AppWindow.keepAwake(false));
        endedBecause = switch (event.reason) {
          _ when _aloneTooLong => 'You were alone, so you left the meeting automatically.',
          DisconnectReason.clientInitiated => 'You left the meeting.',
          DisconnectReason.duplicateIdentity => 'You joined this meeting from another window.',
          DisconnectReason.roomDeleted => 'The meeting has ended.',
          _ => 'You lost connection to the meeting.',
        };
        notifyListeners();
      })
      ..listen((event) {
        if (event is! DataReceivedEvent) _changed();
      });
  }

  void _changed() {
    if (endedBecause != null) return;
    notifyListeners();
    alone.update(alone: people.length <= 1);
    if (sharing && !_busy && presenter != _me) unawaited(stopSharing());
  }

  /// How long the meeting has been going on: the same for everyone, also for people who join late.
  /// Everyone passes on the earliest time they know, so it survives the first person leaving.
  Duration get duration {
    final now = DateTime.now().add(_ahead);
    final start = _started(now);
    final known = int.tryParse(_me?.attributes['started'] ?? '');
    if (_me != null && !reconnecting && (known == null || known > start) && start != _passedOn) {
      _passedOn = start;
      unawaited(_set({'started': '$start'}));
    }
    return Duration(milliseconds: now.millisecondsSinceEpoch - start);
  }

  int? _passedOn;

  int _started(DateTime now) {
    final latest = now.millisecondsSinceEpoch;
    final earliest = latest - const Duration(days: 1).inMilliseconds;
    var start = latest;
    for (final p in people) {
      for (final time in [
        p.joinedAt.millisecondsSinceEpoch,
        int.tryParse(p.attributes['started'] ?? '') ?? 0,
      ]) {
        if (time > earliest && time < start) start = time;
      }
    }
    return start;
  }

  Future<void> _measureSpeed() async {
    final me = _me;
    if (me == null || reconnecting) return;
    if (_speedMeasured case final last? when last.elapsed < _speedNotSoonerThan) return;
    final before = double.tryParse(me.attributes['speed'] ?? '');
    // Do not make a struggling call worse.
    if (me.connectionQuality == ConnectionQuality.poor && before != null) return;
    _speedMeasured = Stopwatch()..start();
    final speed = await measureSpeed(link.server, before: before);
    if (speed != null && endedBecause == null) await _set({'speed': speed.toStringAsFixed(1)});
  }

  Future<void> _sendChat(String text) async {
    final me = _me;
    if (me == null || reconnecting) throw const RazaException('Not connected.');
    await me.publishData(utf8.encode(text), reliable: true, topic: chatTopic);
    chat.add(from: me.identity, name: me.name, colour: colourOf(me), mine: true, text: text);
  }

  void _sendFile(ChatFile file) {
    final me = _me;
    if (me == null) return;
    chat.add(
      from: me.identity,
      name: me.name,
      colour: colourOf(me),
      mine: true,
      text: '',
      file: file,
    );
    _files.send(file);
  }

  /// Tells the others where this person points on the shared screen.
  void point(Pointing pointing) {
    // Moves may be dropped on a bad connection because the next one replaces them.
    unawaited(
      _me
          ?.publishData(
            pointing.write(),
            reliable: pointing.type != PointingType.move,
            topic: pointingTopic,
          )
          .catchError((Object _) {}),
    );
  }

  void _receive(RemoteParticipant from, {String text = '', ChatFile? file}) {
    chat.add(
      from: from.identity,
      name: from.name,
      colour: colourOf(from),
      mine: false,
      text: text,
      file: file,
    );
    // Someone who is looking at the chat sees it.
    final looking =
        chat.open && WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (!looking) onSound?.call(CallSound.message);
  }

  void _onData(DataReceivedEvent event) {
    final from = event.participant;
    if (from == null) {
      // From the server.
      if (event.topic == doorTopic) door.receive(event.data);
      return;
    }
    if (event.topic == chatTopic) {
      final text = readChat(event.data);
      if (text == null) return;
      log?.call({'event': 'chat', 'text': text});
      _receive(from, text: text);
    }
    if (event.topic == askTopic) unawaited(_files.answer(from.identity, event.data));
    if (event.topic != pointingTopic) return;
    final pointing = Pointing.read(event.data);
    if (pointing == null) return;
    if (!sharing) return _pointings.add((from: from, pointing: pointing));
    if (!cursorsOn) return;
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

  static Color colourOf(Participant person) => teamColour(person.attributes['colour']);

  /// Without its opacity, as cursor_overlay.cpp takes it.
  static int _colourOf(Participant person) => colourOf(person).toARGB32() & 0xffffff;

  /// Picks a colour nobody else has. If two people pick the same one, the higher identity moves.
  void _pickColour() {
    final me = _me;
    if (me == null) return;
    final others = _room.remoteParticipants.values;
    final clash = others.any(
      (p) => p.attributes['colour'] == _colour && p.identity.compareTo(me.identity) < 0,
    );
    if (_colour == null || clash) {
      _colour = teamColours.firstWhere(
        (c) => others.every((p) => p.attributes['colour'] != c),
        orElse: () => teamColours.first,
      );
      unawaited(_set({'colour': _colour!}));
    }
    for (final p in others) {
      log?.call({'event': 'person', 'name': p.name, 'colour': _colourOf(p)});
    }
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
      unawaited(_checkUpload(_shared));
    } catch (error) {
      log?.call({'event': 'share-failed', 'error': '$error'});
      await track?.stop();
      await _cursors.stop();
      throw const RazaException('Could not share your screen.');
    }
  });

  /// What the viewers can download, in megabits per second.
  List<double?> get _speeds => [
    for (final p in _room.remoteParticipants.values)
      double.tryParse(p.attributes['speed'] ?? '')?.clamp(0, 50),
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

  /// Has the upload speed measured again while WebRTC believes it is too low for the screen.
  Future<void> _checkUpload(LocalTrackPublication? shared) async {
    for (var i = 0; i < 5; i++) {
      await Future<void>.delayed(const Duration(seconds: 2));
      if (shared == null || _shared != shared) return;
      try {
        final stats = await shared.track?.sender?.getStats() ?? const [];
        final speeds = stats.map((s) => s.values['availableOutgoingBitrate']).whereType<num>();
        if (speeds.isEmpty || speeds.first > _bitrate * 0.75) continue;
        log?.call({'event': 'measure-upload', 'believed': speeds.first, 'needed': _bitrate});
        await measureUploadAgain(_room);
      } catch (error) {
        log?.call({'event': 'measure-upload-failed', 'error': '$error'});
      }
    }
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

  Future<void> toggleMic() => _setMic(!micOn);

  Future<void> _setMic(bool on) async {
    try {
      await _me?.setMicrophoneEnabled(on);
    } catch (error) {
      log?.call({'event': 'mic-problem', 'error': '$error'});
      notice.value =
          'Could not start your microphone. Is it plugged in, and not used by another app?';
    }
    _changed();
  }

  /// Whether someone who is muted holds the space bar to talk.
  bool get talking => _talking;
  bool _talking = false;
  Future<void> _turning = Future.value();

  void talk(bool on) {
    if (on == _talking || on && micOn) return;
    _talking = on;
    _changed();
    // One after another, also if the key is only tapped.
    _turning = _turning.then((_) async {
      if (endedBecause == null) await _setMic(on);
      log?.call({'event': 'talk', 'on': on, 'mic': micOn});
    });
  }

  Future<void> toggleCamera() async {
    try {
      await _me?.setCameraEnabled(
        !cameraOn,
        cameraCaptureOptions: CameraCaptureOptions(deviceId: _cameraId.isEmpty ? null : _cameraId),
      );
      log?.call({'event': 'camera', 'on': cameraOn});
    } catch (error) {
      log?.call({
        'event': 'camera-problem',
        'error': '$error',
        if (log != null) 'cameras': '${await Hardware.instance.videoInputs()}',
      });
      notice.value = 'Could not start your camera. Is it plugged in, and not used by another app?';
    }
    _changed();
  }

  Future<void> chooseMic(String id) async {
    for (final device in await Hardware.instance.audioInputs()) {
      if (device.deviceId == id) await _room.setAudioInputDevice(device);
    }
  }

  Future<void> chooseSpeaker(String id) async {
    try {
      final wanted = id.isEmpty ? await AppWindow.defaultSpeaker() : id;
      for (final device in await Hardware.instance.audioOutputs()) {
        if (device.deviceId == wanted) await _room.setAudioOutputDevice(device);
      }
    } on Exception catch (error) {
      log?.call({'event': 'speaker-problem', 'error': '$error'});
      notice.value = 'Could not use that speaker. Is it plugged in?';
    }
  }

  Future<void> chooseCamera(String id) async {
    _cameraId = id;
    final camera = _me?.getTrackPublicationBySource(TrackSource.camera);
    if (camera == null) return;
    // Starting it again uses the chosen one.
    final wasOn = !camera.muted;
    await _me?.removePublishedTrack(camera.sid);
    if (wasOn) await toggleCamera();
    _changed();
  }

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

  Future<void> leave({bool aloneTooLong = false}) async {
    _aloneTooLong = aloneTooLong;
    await _cursors.stop();
    await _room.disconnect();
  }

  Future<void> close() async {
    _files.close();
    _speedTimer?.cancel();
    await _pointings.close();
    await _events.dispose();
    await _room.dispose();
    alone.dispose();
    door.dispose();
    chat.dispose();
    notice.dispose();
    dispose();
  }
}
