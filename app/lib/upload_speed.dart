// These parts of the libraries are not public, but offer the only place for this.
// ignore_for_file: implementation_imports, invalid_use_of_internal_member
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:flutter_webrtc/src/native/rtc_peerconnection_impl.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:livekit_client/src/core/engine.dart';

/// A room that can measure the upload speed again ([measureUploadAgain]).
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

/// WebRTC measures the upload speed only as sending starts. When the first pictures get in the way
/// of that, it believes in about 1 Mbps and corrects itself by 8% per second: about 1 in 4 shares
/// showed 3 pictures per second for half a minute. It measures again, with a burst of a few
/// hundredths of a second, when the highest speed allowed goes up. That is set in the server's answer.
Future<void> measureUploadAgain(Room room) async {
  final connection = room.engine.publisher?.pc;
  if (connection is! _Connection) return;
  connection.highest += 500;
  await room.engine.negotiate();
}

/// Waits until little is left to send. The library waits for a signal that never comes on Windows,
/// so that it stops for good after 2 MB. This asks, and then also lets the library go on.
Future<void> waitForUpload(Room room) async {
  while (!room.engine.isClosed) {
    final connection = room.engine.publisher?.pc;
    final channel = connection is _Connection ? connection.reliable : null;
    try {
      final left = await channel?.getBufferedAmount();
      if (left != null && left < 250000) {
        channel!.onBufferedAmountLow?.call(left);
        return;
      }
    } catch (_) {
      // Reconnecting. A new channel comes soon, or the call ends.
    }
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  throw StateError('The call has ended');
}

class _Connection extends RTCPeerConnectionNative {
  _Connection(super.id, super.configuration);

  /// The channel for chat and files.
  RTCDataChannel? reliable;

  @override
  Future<RTCDataChannel> createDataChannel(String label, RTCDataChannelInit options) async {
    final channel = await super.createDataChannel(label, options);
    if (label == '_reliable') reliable = channel;
    return channel;
  }

  /// In kilobits per second: more than a camera and a shared screen need together.
  int highest = 7500;

  @override
  Future<void> setRemoteDescription(RTCSessionDescription description) {
    final sdp = description.sdp;
    return super.setRemoteDescription(
      description.type == 'answer' && sdp != null && highest > 7500
          ? RTCSessionDescription(withHighestSpeed(sdp, highest), description.type)
          : description,
    );
  }
}

/// [answer] with the highest speed added for VP8, which all of Raza's video uses.
String withHighestSpeed(String answer, int kilobits) => answer.replaceAllMapped(
  RegExp(r'^a=rtpmap:(\d+) VP8/90000\r\n', multiLine: true),
  (m) => '${m[0]}a=fmtp:${m[1]} x-google-max-bitrate=$kilobits\r\n',
);
