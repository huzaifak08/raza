import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'alone.dart';
import 'api.dart';
import 'call.dart' show durationText;
import 'chat.dart' show summaryOf;
import 'connection.dart';
import 'island_view.dart';
import 'meeting.dart';
import 'offscreen.dart';
import 'settings.dart';

const _appearsAfter = Duration(milliseconds: 400); // not when only switching past another app
const _newsLasts = Duration(seconds: 4);
const _askLasts = Duration(seconds: 3);

/// The meeting in a small window above other apps, while Raza is minimized or behind them. What it
/// shows is in island_view.dart, and the window itself is windows/runner/island.cpp.
class Island {
  Island({required this.settings, this.log});
  final Settings settings;
  final void Function(Map<String, Object?> event)? log;

  static const _channel = MethodChannel('raza/island');
  final _picture = Offscreen();

  Meeting? _meeting;
  IslandStatus? _status;
  bool _background = false;
  bool _hover = false;
  double _scale = 1;
  bool _shown = false;
  String? _news;
  bool _askToLeave = false;
  bool _drawing = false;
  bool _again = false;
  String _drawn = '';
  String? _atDoor; // whose question is showing
  Timer? _appear, _clock, _newsTimer, _askTimer;

  Listenable _changes(Meeting meeting) =>
      Listenable.merge([meeting, meeting.chat, meeting.alone, meeting.notice, meeting.door]);

  void start(Meeting meeting) {
    _stop();
    _meeting = meeting;
    _status = _read(meeting);
    _changes(meeting).addListener(_onChange);
    _channel.setMethodCallHandler(_onCall);
    unawaited(_call('start'));
  }

  /// Still tells someone who does not see the app that the meeting is over, and why.
  void end(String because) {
    final meeting = _meeting;
    if (meeting == null) return;
    _changes(meeting).removeListener(_onChange);
    _meeting = null;
    _hover = false;
    if (!_shown || !settings.island) return _stop();
    _tell(because, then: _stop);
  }

  void _stop() {
    if (_meeting case final meeting?) _changes(meeting).removeListener(_onChange);
    for (final timer in [_appear, _clock, _newsTimer, _askTimer]) {
      timer?.cancel();
    }
    _meeting = null;
    _status = null;
    _news = null;
    _background = _hover = _shown = _askToLeave = false;
    _drawn = '';
    unawaited(_call('stop'));
  }

  Future<T?> _call<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on MissingPluginException {
      return null; // not on Windows
    }
  }

  Future<void> _onCall(MethodCall call) async {
    switch (call.method) {
      case 'state':
        final state = (call.arguments as Map<Object?, Object?>).cast<String, Object?>();
        _scale = state['scale']! as double;
        _hover = state['hover']! as bool;
        if (!_hover) _askToLeave = false;
        _setBackground(state['background']! as bool);
        _draw();
      case 'press':
        await _press(call.arguments as String);
      case 'moved':
        settings.islandX = call.arguments as double;
    }
  }

  void _setBackground(bool background) {
    if (background == _background) return;
    _background = background;
    _appear?.cancel();
    _clock?.cancel();
    _shown = false;
    _drawn = '';
    if (!background) {
      if (_meeting == null) _stop(); // it only still told that the meeting is over
      return;
    }
    _appear = Timer(_appearsAfter, () {
      _shown = true;
      _draw();
      _clock = Timer.periodic(const Duration(seconds: 1), (_) => _draw());
    });
  }

  IslandStatus _read(Meeting meeting) {
    final presenter = meeting.presenter;
    final last = meeting.chat.messages.lastOrNull;
    return (
      time: durationText(meeting.duration),
      people: [
        for (final p in meeting.people)
          (
            id: p.identity,
            name: p.name,
            colour: Meeting.colourOf(p),
            me: meeting.isMe(p),
            mic: p.isMicrophoneEnabled(),
            speaking: p.isSpeaking,
            connection: connectionOf(p.connectionQuality, p.attributes['speed']),
          ),
      ],
      presenter: presenter?.name,
      presenting: meeting.sharing,
      mic: meeting.micOn,
      camera: meeting.cameraOn,
      cursors: meeting.cursorsOn,
      busy: meeting.busy,
      reconnecting: meeting.reconnecting,
      unread: meeting.chat.unread,
      waiting: meeting.door.asking.length,
      message: last == null || last.mine
          ? null
          : (name: last.name, colour: last.colour, text: summaryOf(last)),
      messages: meeting.chat.messages.length,
      problem: meeting.notice.value,
    );
  }

  void _onChange() {
    final meeting = _meeting;
    // The end of the meeting comes through end().
    if (meeting == null || meeting.endedBecause != null) return;
    final before = _status!;
    final now = _status = _read(meeting);
    if (newsBetween(before, now) case final news?) _tell(news);
    _draw();
  }

  void _tell(String news, {void Function()? then}) {
    _news = news;
    _newsTimer?.cancel();
    _newsTimer = Timer(_newsLasts, () {
      _news = null;
      then == null ? _draw() : then();
    });
    _draw();
  }

  Future<void> _press(String button) async {
    log?.call({'event': 'island-press', 'button': button});
    final meeting = _meeting;
    if (meeting == null) return _call('openApp');
    if (button != 'leave') _askToLeave = false;
    try {
      switch (button) {
        case 'mic':
          await meeting.toggleMic();
        case 'camera':
          await meeting.toggleCamera();
        case 'stop':
          await meeting.stopSharing();
        case 'cursors':
          await meeting.toggleCursors();
        case 'chat':
          meeting.chat.open = true;
          await _call('openApp');
        case 'stay':
          meeting.alone.stay();
        case 'let-in' || 'decline':
          if (_atDoor case final id?) unawaited(meeting.door.decide(id, ok: button == 'let-in'));
        case 'leave-now':
          meeting.alone.leave();
        case 'leave' when _askToLeave:
          await meeting.leave();
        case 'leave':
          _askToLeave = true;
          _askTimer?.cancel();
          _askTimer = Timer(_askLasts, () {
            _askToLeave = false;
            _draw();
          });
        case 'off':
          _hover = false;
          _tell(
            'Turned off. You can turn it on again in Raza, in the corner of the call.',
            then: () {
              settings.island = false;
              unawaited(_call('hide'));
            },
          );
        default:
          await _call('openApp');
      }
    } on RazaException catch (error) {
      meeting.notice.value = error.message;
    }
    _draw();
  }

  /// Only one picture at a time. Changes in the meantime make one more.
  Future<void> _draw() async {
    if (_drawing) {
      _again = true;
      return;
    }
    _drawing = true;
    try {
      do {
        _again = false;
        await _drawOnce();
      } while (_again);
    } catch (error) {
      log?.call({'event': 'island-failed', 'error': '$error'});
    } finally {
      _drawing = false;
    }
  }

  Future<void> _drawOnce() async {
    if (!_shown || !settings.island) return;
    final meeting = _meeting;
    if (meeting != null) _status = _read(meeting);
    final status = _status;
    if (status == null) return;

    final left = meeting?.alone.left;
    // It shows for a moment that someone came, and then only how many wait. The mouse keeps what it is
    // over, so that the buttons do not move away from under it.
    final knock = meeting?.door.knock;
    final asking =
        knock ??
        meeting?.door.asking.where((p) => p.id == _atDoor).firstOrNull ??
        meeting?.door.asking.firstOrNull;
    final knocking =
        asking != null &&
        (_drawn.startsWith('door ') ? _hover || knock != null : knock != null && !_hover);
    _atDoor = asking?.id;
    final news = _news;
    final (view, about, widget) = switch (null) {
      _ when left != null => ('alone', '$left', IslandAlone(text: leavingText(left))),
      _ when knocking => ('door', asking.name, IslandDoor(name: asking.name)),
      _ when _hover && meeting != null => (
        'open',
        '$status$_askToLeave${asking?.name}',
        IslandOpen(status: status, askToLeave: _askToLeave, waiting: asking?.name),
      ),
      _ when news != null => ('news', news, IslandNews(time: status.time, text: news)),
      _ => ('small', '', IslandSmall(status: status)),
    };
    // The others would see it in the video of the screen.
    final hideFromVideo = meeting != null && (meeting.sharing || meeting.busy);
    final what = '$view $about ${smallText(status)} $_scale $hideFromVideo';
    if (what == _drawn) return;
    final before = _drawn;
    _drawn = what;

    final clock = Stopwatch()..start();
    final picture = await _picture.draw(widget, _scale);
    if (!_shown || !settings.island || _drawn != what) return;
    final shown = await _call<bool>('show', {
      ...picture,
      'radius': (view == 'open' ? 24.0 : 20.0) * _scale,
      'x': settings.islandX,
      'hideFromVideo': hideFromVideo,
    });
    if (!before.startsWith('$view ')) {
      log?.call({
        'event': 'island',
        'view': view,
        'about': about,
        'shown': shown,
        'took': clock.elapsedMilliseconds,
        'hiddenFromVideo': hideFromVideo,
        'width': picture['width'],
        'height': picture['height'],
        'buttons': picture['buttons'],
      });
    }
  }
}
