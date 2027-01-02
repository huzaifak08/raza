import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' show DesktopCapturerSource;
import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import 'alone.dart';
import 'api.dart';
import 'chat.dart';
import 'connection.dart';
import 'door.dart';
import 'invite.dart';
import 'meeting.dart';
import 'people.dart';
import 'settings.dart';
import 'shared_screen.dart';
import 'theme.dart';
import 'window.dart';

const _noticeLasts = Duration(seconds: 6);

/// The call itself. Laid out like src/Call.tsx.
class CallView extends StatefulWidget {
  const CallView({super.key, required this.meeting, required this.settings});
  final Meeting meeting;
  final Settings settings;

  @override
  State<CallView> createState() => _CallViewState();
}

class _CallViewState extends State<CallView> with WidgetsBindingObserver {
  bool _full = false;
  bool _copied = false;
  Timer? _noticeTimer;
  bool _minimized = false;
  bool _peopleOpen = false;
  bool _asking = false; // whether this person, who is alone, wants to stay

  Meeting get _meeting => widget.meeting;
  Chat get _chat => _meeting.chat;

  @override
  void initState() {
    super.initState();
    _meeting.addListener(_onChange);
    _meeting.notice.addListener(_onNotice);
    _chat.addListener(_onChat);
    _meeting.alone.addListener(_onAlone);
    HardwareKeyboard.instance.addHandler(_onKey);
    FocusManager.instance.addEarlyKeyEventHandler(_onSpace);
    WidgetsBinding.instance.addObserver(this);
    _onNotice(); // the camera or microphone may have failed already
  }

  @override
  void dispose() {
    _meeting.removeListener(_onChange);
    _meeting.notice.removeListener(_onNotice);
    _chat.removeListener(_onChat);
    _meeting.alone.removeListener(_onAlone);
    HardwareKeyboard.instance.removeHandler(_onKey);
    FocusManager.instance.removeEarlyKeyEventHandler(_onSpace);
    WidgetsBinding.instance.removeObserver(this);
    _noticeTimer?.cancel();
    if (_full) unawaited(AppWindow.fullScreen(false));
    super.dispose();
  }

  /// Nobody sees the videos while the app is minimized, but drawing them would go on, and hold up the
  /// island (island.dart). Without them they are not even downloaded.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // The app does not hear the key go up in another window.
    if (state != AppLifecycleState.resumed) _meeting.talk(false);
    final minimized = state == AppLifecycleState.hidden || state == AppLifecycleState.paused;
    if (minimized == _minimized) return;
    setState(() => _minimized = minimized);
    // Flutter draws nothing more by itself now.
    if (minimized) WidgetsBinding.instance.scheduleForcedFrame();
  }

  /// Someone else's shared screen, which this person can watch.
  bool get _watching => switch (_meeting.presenter) {
    null => false,
    final presenter => !_meeting.isMe(presenter),
  };

  void _onChange() {
    if (_full && !_watching) _setFull(false);
  }

  /// Only one panel at a time.
  void _onChat() {
    if (_chat.open && _peopleOpen) setState(() => _peopleOpen = false);
  }

  void _setPeople(bool open) {
    if (open) {
      _chat.open = false;
      _meeting.door.hideKnock();
    }
    setState(() => _peopleOpen = open);
  }

  void _onAlone() {
    final ask = _meeting.alone.left != null;
    if (ask == _asking) return;
    _asking = ask;
    if (!ask) return Navigator.pop(context);
    unawaited(
      showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (context) => PopScope(canPop: false, child: AloneDialog(alone: _meeting.alone)),
      ),
    );
  }

  void _onNotice() {
    _noticeTimer?.cancel();
    if (_meeting.notice.value == null) return;
    _noticeTimer = Timer(_noticeLasts, () => _meeting.notice.value = null);
  }

  void _setFull(bool full) {
    if (full == _full) return;
    setState(() => _full = full);
    unawaited(AppWindow.fullScreen(full));
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !(ModalRoute.of(context)?.isCurrent ?? true)) return false;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      if (_chat.open) {
        _chat.open = false;
      } else if (_peopleOpen) {
        _setPeople(false);
      } else if (_full) {
        _setFull(false);
      } else {
        return false;
      }
      return true;
    }
    if (event.logicalKey == LogicalKeyboardKey.f11 && _watching) {
      _setFull(!_full);
      return true;
    }
    return false;
  }

  /// Muted people can hold the space bar to talk.
  KeyEventResult _onSpace(KeyEvent event) {
    if (event.logicalKey != LogicalKeyboardKey.space) return KeyEventResult.ignored;
    if (_meeting.talking) {
      if (event is KeyUpEvent) _meeting.talk(false);
      return KeyEventResult.handled;
    }
    if (event is! KeyDownEvent || _meeting.micOn) return KeyEventResult.ignored;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    if (keys.isControlPressed || keys.isAltPressed || keys.isMetaPressed) {
      return KeyEventResult.ignored;
    }
    // Someone is typing, or went to a button with the keyboard.
    final focus = FocusManager.instance.primaryFocus?.context;
    if (focus?.findAncestorStateOfType<EditableTextState>() != null ||
        focus?.findAncestorWidgetOfExactType<InkWell>() != null) {
      return KeyEventResult.ignored;
    }
    _meeting.talk(true);
    return KeyEventResult.handled;
  }

  Future<void> _try(Future<void> Function() action) async {
    try {
      await action();
    } on RazaException catch (error) {
      _meeting.notice.value = error.message;
    }
  }

  Future<void> _share() async {
    final screens = await _meeting.screens();
    if (!mounted) return;
    if (screens.isEmpty) throw const RazaException('No screen was found.');
    final screen = screens.length == 1 ? screens.first : await _choose(screens);
    if (screen != null) await _meeting.share(screen);
  }

  Future<DesktopCapturerSource?> _choose(List<DesktopCapturerSource> screens) => showDialog(
    context: context,
    builder: (context) => Dialog(
      backgroundColor: Colors.transparent,
      child: GlassCard(
        width: 620,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 16,
          children: [
            const Text(
              'Which screen?',
              style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700),
            ),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final (i, screen) in screens.indexed)
                  InkWell(
                    borderRadius: BorderRadius.circular(16),
                    onTap: () => Navigator.pop(context, screen),
                    child: Ink(
                      width: 270,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Look.glass,
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: Look.line),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 10,
                        children: [
                          if (screen.thumbnail case final picture? when picture.isNotEmpty)
                            ClipRRect(
                              borderRadius: BorderRadius.circular(8),
                              child: Image.memory(picture, width: 246, gaplessPlayback: true),
                            ),
                          Text('Screen ${i + 1}'),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );

  Future<void> _copyLink() async {
    await Clipboard.setData(ClipboardData(text: '${_meeting.link}'));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  void _invite() => unawaited(
    showDialog<void>(
      context: context,
      builder: (context) => InviteDialog(
        link: _meeting.link,
        name: _meeting.people.firstOrNull?.name ?? '',
        settings: widget.settings,
        onCopyLink: _copyLink,
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    body: ListenableBuilder(
      listenable: Listenable.merge([_meeting, _chat, _meeting.door]),
      builder: (context, _) {
        final presenter = _meeting.presenter;
        final people = _meeting.people;
        return ColoredBox(
          color: _full ? Colors.black : Look.background,
          child: Stack(
            children: [
              if (!_full)
                const Positioned(
                  left: 0,
                  right: 0,
                  bottom: -240,
                  child: Center(
                    child: Glow(at: Alignment.center, size: 260, colour: Color(0x30f25d0d)),
                  ),
                ),
              Column(
                key: const ValueKey('call'),
                children: [
                  if (_meeting.reconnecting)
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(8),
                      color: Look.accent,
                      child: const Text(
                        'Connection lost. Reconnecting…',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Look.onAccent, fontWeight: FontWeight.w600),
                      ),
                    ),
                  Expanded(
                    key: const ValueKey('content'),
                    child: Padding(
                      padding: EdgeInsets.all(_full ? 0 : 12),
                      child: _content(presenter, people),
                    ),
                  ),
                  if (!_full) ...[
                    if (people.length == 1 && presenter == null)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
                        child: Text(
                          'You are the only one here. Add people by email, or copy the link and '
                          'send it yourself.',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: Look.muted),
                        ),
                      ),
                    _bottom(presenter),
                  ],
                ],
              ),
              Positioned(
                // Beside an open panel, not over it.
                right: _chat.open || _peopleOpen ? 344 : 12,
                bottom: _full ? 72 : 96,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 8,
                  children: [
                    if (!_peopleOpen)
                      DoorKnock(door: _meeting.door, onOpen: () => _setPeople(true)),
                    ChatPeek(chat: _chat),
                  ],
                ),
              ),
              Positioned(left: 24, right: 24, bottom: 96, child: _Notice(_meeting.notice)),
              if (_meeting.talking)
                const Positioned(left: 24, right: 24, bottom: 100, child: _Talking()),
            ],
          ),
        );
      },
    ),
  );

  Widget _content(Participant? presenter, List<Participant> people) => LayoutBuilder(
    builder: (context, constraints) {
      final tiles = [
        for (final p in people)
          _Tile(person: p, me: _meeting.isMe(p), sharing: p == presenter, showCamera: !_minimized),
      ];
      // With a panel open there is sometimes not enough room for the faces as well.
      final showTiles = !_full && !((_chat.open || _peopleOpen) && constraints.maxWidth < 1000);
      return Row(
        spacing: _full ? 0 : 12,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (presenter == null)
            Expanded(child: _grid(tiles))
          else ...[
            Expanded(key: const ValueKey('stage'), child: _stage(presenter)),
            if (showTiles)
              SizedBox(
                width: 208,
                child: ListView.separated(
                  itemCount: tiles.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 12),
                  itemBuilder: (_, i) => AspectRatio(aspectRatio: 16 / 9, child: tiles[i]),
                ),
              ),
          ],
          if (_chat.open) ChatPanel(chat: _chat),
          if (_peopleOpen)
            PeoplePanel(meeting: _meeting, onAdd: _invite, onClose: () => _setPeople(false)),
        ],
      );
    },
  );

  Widget _grid(List<Widget> tiles) => Column(
    spacing: 12,
    children: [
      for (var i = 0; i < tiles.length; i += 2)
        Expanded(
          child: Row(
            spacing: 12,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: tiles[i]),
              if (i + 1 < tiles.length)
                Expanded(child: tiles[i + 1])
              else if (tiles.length > 1)
                const Spacer(),
            ],
          ),
        ),
    ],
  );

  Widget _stage(Participant presenter) {
    final track = Meeting.screenOf(presenter);
    return ClipRRect(
      borderRadius: BorderRadius.circular(_full ? 0 : 20),
      child: ColoredBox(
        color: Colors.black,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_meeting.isMe(presenter))
              _Sharing(
                meeting: _meeting,
                onStop: _meeting.busy ? null : () => _try(_meeting.stopSharing),
              )
            else if (track != null && !_minimized)
              SharedScreen(
                key: ValueKey(track.sid),
                meeting: _meeting,
                presenter: presenter,
                track: track,
              ),
            if (!_meeting.isMe(presenter))
              Positioned(
                right: 12,
                bottom: 12,
                child: Row(
                  spacing: 8,
                  children: [
                    if (_full) ...[
                      _mic(44),
                      if (_peopleOpen || _meeting.door.asking.isNotEmpty) _peopleButton(44),
                      _chatButton(44),
                    ],
                    _StageButton(
                      child: RoundButton(
                        icon: _full ? Icons.fullscreen_exit : Icons.fullscreen,
                        label: _full ? 'Exit full screen (Esc)' : 'Full screen (F11)',
                        width: 44,
                        height: 44,
                        style: RoundStyle.clear,
                        onPressed: () => _setFull(!_full),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  String get _muteKeys => _meeting.muteShortcut ? ' (Ctrl+Alt+M, in any app)' : '';

  String get _micLabel => '${_meeting.micOn ? 'Mute' : 'Unmute, or hold Space to talk'}$_muteKeys';

  Widget _mic(double size) => RoundButton(
    icon: _meeting.micOn ? Icons.mic_none : Icons.mic_off,
    label: _micLabel,
    style: _meeting.micOn ? RoundStyle.normal : RoundStyle.off,
    width: size,
    height: size,
    onPressed: _meeting.toggleMic,
  );

  Widget _chatButton(double width) => RoundButton(
    icon: Icons.chat_outlined,
    label: 'Chat',
    style: _chat.open ? RoundStyle.active : RoundStyle.normal,
    width: width,
    height: width == 56 ? 48 : width,
    badge: _chat.unread,
    onPressed: () => _chat.open = !_chat.open,
  );

  Widget _peopleButton(double width) => RoundButton(
    icon: Icons.people_alt_outlined,
    label: 'People',
    style: _peopleOpen ? RoundStyle.active : RoundStyle.normal,
    width: width,
    height: width == 56 ? 48 : width,
    badge: _meeting.door.asking.length,
    onPressed: () => _setPeople(!_peopleOpen),
  );

  Widget _bottom(Participant? presenter) {
    final mine = presenter != null && _meeting.isMe(presenter);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Row(
        children: [
          Expanded(child: _MeetingTime(_meeting)),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Look.panel, borderRadius: BorderRadius.circular(30)),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 12,
              children: [
                _DeviceButton(
                  icon: _meeting.micOn ? Icons.mic_none : Icons.mic_off,
                  label: _micLabel,
                  tooltip: 'Choose microphone and speaker',
                  on: _meeting.micOn,
                  onPressed: _meeting.toggleMic,
                  choices: [
                    (
                      title: 'Microphone',
                      none: 'No microphone was found.',
                      devices: Hardware.instance.audioInputs,
                      withDefault: false,
                      chosen: widget.settings.micId,
                      onChosen: (id) {
                        widget.settings.micId = id;
                        unawaited(_meeting.chooseMic(id));
                      },
                    ),
                    (
                      title: 'Speaker',
                      none: 'No speaker was found.',
                      devices: Hardware.instance.audioOutputs,
                      withDefault: true,
                      chosen: widget.settings.speakerId,
                      onChosen: (id) {
                        widget.settings.speakerId = id;
                        unawaited(_meeting.chooseSpeaker(id));
                      },
                    ),
                  ],
                  option: (
                    text: 'Sounds for people and messages',
                    on: widget.settings.sounds,
                    onPressed: () => widget.settings.sounds = !widget.settings.sounds,
                  ),
                ),
                _DeviceButton(
                  icon: _meeting.cameraOn ? Icons.videocam_outlined : Icons.videocam_off_outlined,
                  label: _meeting.cameraOn ? 'Turn camera off' : 'Turn camera on',
                  tooltip: 'Choose camera',
                  on: _meeting.cameraOn,
                  onPressed: _meeting.toggleCamera,
                  choices: [
                    (
                      title: 'Camera',
                      none: 'No camera was found.',
                      devices: Hardware.instance.videoInputs,
                      withDefault: false,
                      chosen: widget.settings.cameraId,
                      onChosen: (id) {
                        widget.settings.cameraId = id;
                        unawaited(_meeting.chooseCamera(id));
                      },
                    ),
                  ],
                ),
                if (mine) ...[
                  RoundButton(
                    icon: Icons.stop_screen_share_outlined,
                    label: 'Stop sharing',
                    style: RoundStyle.active,
                    onPressed: _meeting.busy ? null : () => _try(_meeting.stopSharing),
                  ),
                  RoundButton(
                    icon: Icons.near_me,
                    label: _meeting.cursorsOn ? 'Turn cursors off' : 'Turn cursors on',
                    style: _meeting.cursorsOn ? RoundStyle.normal : RoundStyle.off,
                    onPressed: _meeting.busy ? null : () => _try(_meeting.toggleCursors),
                  ),
                ] else
                  RoundButton(
                    icon: Icons.screen_share_outlined,
                    label: presenter == null
                        ? 'Share entire screen'
                        : '${presenter.name} is sharing',
                    onPressed: _meeting.busy || presenter != null ? null : () => _try(_share),
                  ),
                RoundButton(icon: Icons.person_add_alt, label: 'Add people', onPressed: _invite),
                // The link is in the Add people box too.
                if (MediaQuery.sizeOf(context).width >= 860)
                  RoundButton(
                    icon: _copied ? Icons.check : Icons.link,
                    label: _copied ? 'Copied' : 'Copy link',
                    onPressed: _copyLink,
                  ),
                _peopleButton(56),
                _chatButton(56),
                RoundButton(
                  icon: Icons.call_end,
                  label: 'Leave',
                  style: RoundStyle.leave,
                  width: 72,
                  onPressed: () => _try(_meeting.leave),
                ),
              ],
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerRight,
              child: RoundButton(
                icon: widget.settings.island
                    ? Icons.picture_in_picture_alt
                    : Icons.picture_in_picture_alt_outlined,
                label: widget.settings.island
                    ? 'Small meeting window: on. It shows above other apps while Raza is in the '
                          'background'
                    : 'Small meeting window: off',
                width: 40,
                height: 40,
                style: RoundStyle.clear,
                onPressed: () => setState(() => widget.settings.island = !widget.settings.island),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Dark behind a button, so it can be seen on any picture.
class _StageButton extends StatelessWidget {
  const _StageButton({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: const Color(0xb30d0c13),
      borderRadius: BorderRadius.circular(22),
    ),
    child: child,
  );
}

/// What the presenter sees instead of their own screen, which would repeat itself endlessly.
class _Sharing extends StatelessWidget {
  const _Sharing({required this.meeting, required this.onStop});
  final Meeting meeting;
  final VoidCallback? onStop;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Column(
        spacing: 16,
        children: [
          const Icon(Icons.screen_share_outlined, size: 48, color: Look.accentLight),
          const Text(
            'You are sharing your screen',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700),
          ),
          Text(
            meeting.cursorsOn
                ? 'Your team’s cursors show on top of everything. You can minimise this window.'
                : 'Your team’s cursors are turned off.',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Look.soft, height: 1.5),
          ),
          SizedBox(
            width: 340,
            child: FilledButton(onPressed: onStop, child: const Text('Stop sharing')),
          ),
        ],
      ),
    ),
  );
}

class _Talking extends StatelessWidget {
  const _Talking();

  @override
  Widget build(BuildContext context) => Center(
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0xff15803d),
        borderRadius: BorderRadius.circular(32),
      ),
      child: const Text(
        'You can talk now. Let go of Space to mute.',
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
    ),
  );
}

class _Notice extends StatelessWidget {
  const _Notice(this.notice);
  final ValueNotifier<String?> notice;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: notice,
    builder: (context, message, _) => message == null
        ? const SizedBox.shrink()
        : Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xff2b1a16),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0x33ffb58c)),
              ),
              child: Text(message, style: const TextStyle(color: Color(0xffffcfb5))),
            ),
          ),
  );
}

class _MeetingTime extends StatefulWidget {
  const _MeetingTime(this.meeting);
  final Meeting meeting;

  @override
  State<_MeetingTime> createState() => _MeetingTimeState();
}

class _MeetingTimeState extends State<_MeetingTime> {
  late final Timer _timer = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _timer.isActive; // starts it
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(left: 12),
    child: Tooltip(
      message: 'Meeting duration',
      child: Text(
        durationText(widget.meeting.duration),
        maxLines: 1,
        style: const TextStyle(
          fontSize: 17.6,
          fontWeight: FontWeight.w500,
          fontFeatures: [FontFeature.tabularFigures()],
        ),
      ),
    ),
  );
}

String durationText(Duration time) {
  String two(int n) => '$n'.padLeft(2, '0');
  final minutesAndSeconds = '${two(time.inMinutes % 60)}:${two(time.inSeconds % 60)}';
  return time.inHours > 0 ? '${time.inHours}:$minutesAndSeconds' : minutesAndSeconds;
}

/// One list of devices in a menu.
typedef DeviceChoice = ({
  String title,
  String none,
  Future<List<MediaDevice>> Function() devices,
  bool withDefault,
  String chosen,
  void Function(String id) onChosen,
});

/// A mic or camera button, with an arrow that opens the list of devices to use.
class _DeviceButton extends StatelessWidget {
  const _DeviceButton({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.on,
    required this.onPressed,
    required this.choices,
    this.option,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final bool on;
  final VoidCallback onPressed;
  final List<DeviceChoice> choices;

  /// Something to turn on or off, below the devices.
  final ({String text, bool on, VoidCallback onPressed})? option;

  Future<void> _choose(BuildContext context) async {
    final items = <PopupMenuEntry<VoidCallback>>[];
    for (final choice in choices) {
      List<MediaDevice> found;
      try {
        found = await choice.devices();
      } on Exception {
        found = [];
      }
      if (items.isNotEmpty) items.add(const PopupMenuDivider(height: 9, color: Look.line));
      items.addAll(deviceItems(choice, found));
    }
    if (option case final option?) {
      items
        ..add(const PopupMenuDivider(height: 9, color: Look.line))
        ..add(_item(option.text, checked: option.on, onPressed: option.onPressed));
    }
    if (!context.mounted) return;
    final box = context.findRenderObject()! as RenderBox;
    final corner = box.localToGlobal(Offset.zero);
    final height = items.fold(16.0, (sum, item) => sum + item.height);
    final chosen = await showMenu<VoidCallback>(
      context: context,
      color: Look.panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Look.line),
      ),
      constraints: const BoxConstraints(maxWidth: 360),
      position: RelativeRect.fromLTRB(
        corner.dx,
        math.max(8, corner.dy - 16 - height),
        corner.dx + 1,
        0,
      ),
      items: items,
    );
    chosen?.call();
  }

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: on ? Look.buttonDim : Look.offDark,
      borderRadius: BorderRadius.circular(on ? 24 : 16),
    ),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: tooltip,
          onPressed: () => _choose(context),
          icon: const Icon(Icons.keyboard_arrow_up, size: 20),
          padding: EdgeInsets.zero,
          style: IconButton.styleFrom(
            fixedSize: const Size(32, 48),
            minimumSize: Size.zero,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            foregroundColor: on ? Look.text : Look.off,
          ),
        ),
        RoundButton(
          icon: icon,
          label: label,
          width: 48,
          style: on ? RoundStyle.normal : RoundStyle.off,
          onPressed: onPressed,
        ),
      ],
    ),
  );
}

List<PopupMenuEntry<VoidCallback>> deviceItems(DeviceChoice choice, List<MediaDevice> found) {
  final known = found.any((d) => d.deviceId == choice.chosen);
  return [
    PopupMenuItem(
      enabled: false,
      height: 32,
      child: Text(choice.title, style: const TextStyle(fontSize: 12.8, color: Look.muted)),
    ),
    if (found.isEmpty) PopupMenuItem(enabled: false, child: Text(choice.none)),
    if (choice.withDefault && found.isNotEmpty)
      _item('Default', checked: !known, onPressed: () => choice.onChosen('')),
    for (final (i, d) in found.indexed)
      _item(
        d.label.isEmpty ? 'Device ${i + 1}' : d.label,
        checked: known ? d.deviceId == choice.chosen : i == 0 && !choice.withDefault,
        onPressed: () => choice.onChosen(d.deviceId),
      ),
  ];
}

PopupMenuItem<VoidCallback> _item(
  String text, {
  required bool checked,
  required VoidCallback onPressed,
}) => PopupMenuItem(
  value: onPressed,
  child: Row(
    mainAxisSize: MainAxisSize.min,
    spacing: 10,
    children: [
      Icon(Icons.check, size: 20, color: checked ? Look.accentLight : Colors.transparent),
      Flexible(
        child: Text(text, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 14.4)),
      ),
    ],
  ),
);

class _Tile extends StatelessWidget {
  const _Tile({
    required this.person,
    required this.me,
    required this.sharing,
    required this.showCamera,
  });
  final Participant person;
  final bool me;
  final bool sharing;
  final bool showCamera;

  @override
  Widget build(BuildContext context) {
    final colour = Meeting.colourOf(person);
    final camera = showCamera ? Meeting.cameraOf(person) : null;
    final small = context.findAncestorWidgetOfExactType<AspectRatio>() != null;
    final connection = connectionOf(person.connectionQuality, person.attributes['speed']);
    final signal = connection == null ? null : Signal(connection.strength, connection.speed);
    final name = _Chip(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        spacing: 6,
        children: [
          CircleAvatar(radius: 5, backgroundColor: colour),
          Flexible(
            child: Text(
              '${person.name}${me ? ' (you)' : ''}${sharing ? ' · sharing' : ''}',
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 13.6),
            ),
          ),
        ],
      ),
    );
    return Container(
      clipBehavior: Clip.antiAlias,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        border: person.isSpeaking
            ? Border.all(color: Look.accentLight, width: 3)
            : Border.all(color: const Color(0x1affffff)),
      ),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xff1b1a22), Color(0xff15141b)],
        ),
      ),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (camera != null)
            VideoTrackRenderer(
              camera,
              key: ValueKey(camera.sid ?? camera.hashCode),
              fit: VideoViewFit.cover,
              mirrorMode: me ? VideoViewMirrorMode.mirror : VideoViewMirrorMode.off,
            )
          else
            Center(
              child: CircleAvatar(
                radius: small ? 24 : 32,
                backgroundColor: colour,
                child: Text(
                  person.name.characters.firstOrNull?.toUpperCase() ?? '?',
                  style: TextStyle(fontSize: small ? 20 : 28, color: Colors.white),
                ),
              ),
            ),
          if (small && signal != null) Positioned(left: 8, top: 8, child: signal),
          Positioned(
            left: 8,
            right: 8,
            bottom: 8,
            child: Row(
              spacing: 6,
              children: [
                Flexible(child: name),
                if (!small) ?signal,
              ],
            ),
          ),
          if (!person.isMicrophoneEnabled())
            Positioned(
              right: 8,
              top: 8,
              child: Tooltip(
                message: '${person.name} is muted',
                child: const CircleAvatar(
                  radius: 14,
                  backgroundColor: Color(0xaa000000),
                  child: Icon(Icons.mic_off, size: 17, color: Look.text),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
    decoration: BoxDecoration(
      color: const Color(0xaa000000),
      borderRadius: BorderRadius.circular(16),
    ),
    child: child,
  );
}

(IconData, Color, String) signalLook(Strength strength) => switch (strength) {
  Strength.weak => (Icons.signal_cellular_alt_1_bar, const Color(0xffff6b6b), 'Weak'),
  Strength.normal => (Icons.signal_cellular_alt_2_bar, const Color(0xffffc24b), 'Normal'),
  Strength.strong => (Icons.signal_cellular_alt, const Color(0xff4cd787), 'Strong'),
};

class Signal extends StatelessWidget {
  const Signal(this.strength, this.speed, {super.key});
  final Strength strength;
  final String? speed;

  @override
  Widget build(BuildContext context) {
    final (icon, colour, text) = signalLook(strength);
    return Tooltip(
      message: '$text connection${speed == null ? '' : ', $speed download'}',
      child: _Chip(
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: 4,
          children: [
            Icon(icon, size: 16, color: colour),
            if (speed case final speed?) Text(speed, style: const TextStyle(fontSize: 13.6)),
          ],
        ),
      ),
    );
  }
}
