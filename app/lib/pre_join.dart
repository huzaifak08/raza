import 'dart:async';

import 'package:livekit_client/livekit_client.dart';
import 'package:material_ui/material_ui.dart';

import 'api.dart';
import 'meeting.dart';
import 'settings.dart';
import 'theme.dart';

/// Name, camera and microphone, before joining. The camera is off at first.
class PreJoin extends StatefulWidget {
  const PreJoin({super.key, required this.settings, required this.onJoin, required this.onHome});
  final Settings settings;
  final Future<void> Function(Choices choices, Waiting waiting) onJoin;
  final VoidCallback onHome;

  @override
  State<PreJoin> createState() => _PreJoinState();
}

class _PreJoinState extends State<PreJoin> {
  late final _name = TextEditingController(text: _settings.name);
  List<MediaDevice> _devices = [];
  bool _camera = false;
  LocalVideoTrack? _picture;
  String? _cameraError;

  /// Goes up with each change, so that a camera that starts too late is closed again.
  int _cameraTry = 0;
  bool _joining = false;
  Waiting _waiting = Waiting();
  String? _error;

  Settings get _settings => widget.settings;

  @override
  void initState() {
    super.initState();
    unawaited(
      Hardware.instance.enumerateDevices().then(
        (devices) {
          if (mounted) setState(() => _devices = devices);
        },
        onError: (Object _) {}, // the normal devices are used
      ),
    );
  }

  @override
  void dispose() {
    unawaited(_closeCamera());
    _name.dispose();
    super.dispose();
  }

  Future<void> _closeCamera() async {
    _cameraTry++;
    final picture = _picture;
    _picture = null;
    await picture?.stop();
    await picture?.dispose();
  }

  Future<void> _openCamera() async {
    await _closeCamera();
    final attempt = _cameraTry;
    setState(() => _cameraError = null);
    LocalVideoTrack? picture;
    try {
      final id = _known('videoinput', _settings.cameraId);
      picture = await LocalVideoTrack.createCameraTrack(
        CameraCaptureOptions(deviceId: id.isEmpty ? null : id),
      );
    } catch (_) {
      // Shown below.
    }
    if (!mounted || attempt != _cameraTry) {
      await picture?.stop();
      await picture?.dispose();
      return;
    }
    setState(() {
      _picture = picture;
      if (picture == null) {
        _cameraError =
            'Could not start your camera. Is it plugged in, and not used by another app?';
      }
    });
  }

  void _toggleCamera() {
    setState(() => _camera = !_camera);
    unawaited(_camera ? _openCamera() : _closeCamera());
  }

  List<MediaDevice> _of(String kind) =>
      _devices.where((d) => d.kind == kind && d.deviceId.isNotEmpty).toList();

  /// The chosen device, or empty when it is not plugged in now.
  String _known(String kind, String id) => _of(kind).any((d) => d.deviceId == id) ? id : '';

  Future<void> _join() async {
    final name = _name.text.trim();
    if (name.isEmpty || _joining) return;
    setState(() {
      _joining = true;
      _waiting = Waiting();
      _error = null;
    });
    _settings.name = name;
    // The call opens it again, and some cameras cannot be open twice.
    await _closeCamera();
    try {
      await widget.onJoin((
        name: name,
        mic: _settings.mic,
        camera: _camera,
        micId: _known('audioinput', _settings.micId),
        cameraId: _known('videoinput', _settings.cameraId),
        speakerId: _known('audiooutput', _settings.speakerId),
      ), _waiting);
    } on RazaException catch (error) {
      if (!mounted) return;
      setState(() {
        _joining = false;
        _error = _waiting.cancelled ? null : error.message;
      });
      if (_camera) unawaited(_openCamera());
    }
  }

  @override
  Widget build(BuildContext context) => RazaPage(
    onHome: widget.onHome,
    child: GlassCard(
      width: 860,
      child: IntrinsicHeight(
        child: Row(
          spacing: 24,
          children: [
            Expanded(flex: 27, child: Center(child: _preview())),
            Expanded(flex: 20, child: _form()),
          ],
        ),
      ),
    ),
  );

  Widget _preview() => ClipRRect(
    borderRadius: BorderRadius.circular(16),
    child: AspectRatio(
      aspectRatio: 16 / 9,
      child: ColoredBox(
        color: const Color(0xff121117),
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_picture case final picture?)
              VideoTrackRenderer(
                picture,
                fit: VideoViewFit.cover,
                mirrorMode: VideoViewMirrorMode.mirror,
              )
            else
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 64),
                child: Center(
                  child: Text(
                    _cameraError ?? (_camera ? 'Starting your camera…' : 'Camera is off'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Look.muted),
                  ),
                ),
              ),
            Align(
              alignment: const Alignment(0, 0.9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  RoundButton(
                    icon: _settings.mic ? Icons.mic_none : Icons.mic_off,
                    label: _settings.mic ? 'Mute' : 'Unmute',
                    style: _settings.mic ? RoundStyle.normal : RoundStyle.off,
                    onPressed: () => setState(() => _settings.mic = !_settings.mic),
                  ),
                  RoundButton(
                    icon: _camera ? Icons.videocam_outlined : Icons.videocam_off_outlined,
                    label: _camera ? 'Turn camera off' : 'Turn camera on',
                    style: _camera ? RoundStyle.normal : RoundStyle.off,
                    onPressed: _joining ? null : _toggleCamera,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );

  Widget _form() => Column(
    mainAxisAlignment: MainAxisAlignment.center,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    spacing: 16,
    children: [
      const Text(
        'Ready to join?',
        style: TextStyle(fontSize: 26, fontWeight: FontWeight.w700, letterSpacing: -0.4),
      ),
      _DeviceMenu(
        icon: Icons.mic_none,
        label: 'Microphone to use',
        devices: _of('audioinput'),
        chosen: _known('audioinput', _settings.micId),
        onChosen: (id) => setState(() => _settings.micId = id),
      ),
      _DeviceMenu(
        icon: Icons.volume_up_outlined,
        label: 'Speaker to use',
        devices: _of('audiooutput'),
        chosen: _known('audiooutput', _settings.speakerId),
        onChosen: (id) => setState(() => _settings.speakerId = id),
      ),
      _DeviceMenu(
        icon: Icons.videocam_outlined,
        label: 'Camera to use',
        devices: _of('videoinput'),
        chosen: _known('videoinput', _settings.cameraId),
        onChosen: (id) {
          setState(() => _settings.cameraId = id);
          if (_camera) unawaited(_openCamera());
        },
      ),
      Labelled(
        'Your name',
        child: TextField(
          controller: _name,
          maxLength: 40,
          readOnly: _joining,
          autofocus: true,
          decoration: const InputDecoration(counterText: ''),
          onSubmitted: (_) => _join(),
        ),
      ),
      if (_error case final error?) ErrorText(error),
      ListenableBuilder(
        listenable: Listenable.merge([_name, _waiting.asking]),
        builder: (context, _) => _joining && _waiting.asking.value
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 16,
                children: [
                  const Text('Waiting for someone in the meeting to let you in…'),
                  TextButton(onPressed: _waiting.cancel, child: const Text('Cancel')),
                ],
              )
            : FilledButton(
                onPressed: _joining || _name.text.trim().isEmpty ? null : _join,
                child: Text(_joining ? 'Joining…' : 'Join meeting'),
              ),
      ),
    ],
  );
}

class _DeviceMenu extends StatelessWidget {
  const _DeviceMenu({
    required this.icon,
    required this.label,
    required this.devices,
    required this.chosen,
    required this.onChosen,
  });

  final IconData icon;
  final String label;
  final List<MediaDevice> devices;
  final String chosen;
  final void Function(String id) onChosen;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 12,
    children: [
      Icon(icon, color: Look.accentLight),
      Expanded(
        child: Tooltip(
          message: label,
          child: DropdownButtonFormField<String>(
            // Starts again when the devices are known.
            key: ValueKey((devices.length, chosen)),
            initialValue: chosen,
            isExpanded: true,
            dropdownColor: Look.panel,
            borderRadius: BorderRadius.circular(12),
            style: const TextStyle(fontFamily: 'Inter', fontSize: 15, color: Look.text),
            items: [
              const DropdownMenuItem(value: '', child: Text('Default')),
              for (final (i, device) in devices.indexed)
                DropdownMenuItem(
                  value: device.deviceId,
                  child: Text(
                    device.label.isEmpty ? 'Device ${i + 1}' : device.label,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: (id) => onChosen(id ?? ''),
          ),
        ),
      ),
    ],
  );
}
