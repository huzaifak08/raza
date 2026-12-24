// These parts of the libraries are not public, but offer the only place for this.
// ignore_for_file: implementation_imports, invalid_use_of_internal_member
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_webrtc/src/native/rtc_peerconnection_impl.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:livekit_client/src/core/engine.dart';

/// A room whose video starts at the speed LiveKit asks for. LiveKit writes that speed
/// (x-google-start-bitrate) into the offer, but WebRTC reads it from the server's answer, which
/// lacks it. WebRTC then starts at 0.3 Mbps and measures for a moment. When that went wrong, about
/// 1 in 4 shares showed 3 pictures per second for half a minute or more.
Room createRoom(RoomOptions options) => Room(
  roomOptions: options,
  engine: Engine(
    connectOptions: const ConnectOptions(),
    roomOptions: options,
    peerConnectionCreate: _createConnection,
  ),
);

Future<RTCPeerConnection> _createConnection(
  Map<String, dynamic> configuration, [
  Map<String, dynamic> constraints = const {},
]) async {
  // As in RTCFactoryNative.createPeerConnection.
  final created = await WebRTC.invokeMethod('createPeerConnection', <String, dynamic>{
    'configuration': configuration,
    'constraints': constraints.isEmpty
        ? {
            'mandatory': <String, dynamic>{},
            'optional': [
              {'DtlsSrtpKeyAgreement': true},
            ],
          }
        : constraints,
  });
  return _Connection(created['peerConnectionId'], configuration);
}

class _Connection extends RTCPeerConnectionNative {
  _Connection(super.id, super.configuration);

  String? _offer;

  @override
  Future<void> setLocalDescription(RTCSessionDescription description) async {
    await super.setLocalDescription(description);
    if (description.type == 'offer') _offer = description.sdp;
  }

  @override
  Future<void> setRemoteDescription(RTCSessionDescription description) {
    final (offer, answer) = (_offer, description.sdp);
    if (description.type != 'answer' || offer == null || answer == null) {
      return super.setRemoteDescription(description);
    }
    return super.setRemoteDescription(
      RTCSessionDescription(withStartSpeed(answer, offer: offer), description.type),
    );
  }
}

/// The [answer] with the start speeds of the [offer], for each kind of video that has one.
String withStartSpeed(String answer, {required String offer}) {
  final speeds = {
    for (final m in RegExp(
      r'^a=fmtp:(\d+) .*?(x-google-start-bitrate=\d+)',
      multiLine: true,
    ).allMatches(offer))
      m[1]!: m[2]!,
  };
  if (speeds.isEmpty || answer.contains('x-google-start-bitrate')) return answer;
  final lines = answer.split('\r\n');
  return [
    for (final (i, line) in lines.indexed) ...[
      if (_codecOf(line, 'fmtp') case final codec? when speeds.containsKey(codec))
        '$line;${speeds[codec]}'
      else
        line,
      // A codec without options gets a line for them.
      if (_codecOf(line, 'rtpmap') case final codec?
          when speeds.containsKey(codec) && !_hasOptions(lines, i, codec))
        'a=fmtp:$codec ${speeds[codec]}',
    ],
  ].join('\r\n');
}

String? _codecOf(String line, String kind) => RegExp('^a=$kind:(\\d+) ').firstMatch(line)?[1];

/// Whether the codec named at line [i] has options in the same part of the description.
bool _hasOptions(List<String> lines, int i, String codec) => lines
    .skip(i + 1)
    .takeWhile((line) => !line.startsWith('m='))
    .any((line) => line.startsWith('a=fmtp:$codec '));
