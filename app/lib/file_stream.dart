// These parts of the library are not public, but offer the only place for this.
// ignore_for_file: implementation_imports, invalid_use_of_internal_member
import 'dart:typed_data';

import 'package:fixnum/fixnum.dart';
import 'package:livekit_client/livekit_client.dart';
import 'package:livekit_client/src/proto/livekit_models.pb.dart'
    show DataPacket, DataStream_ByteHeader, DataStream_Chunk, DataStream_Header, DataStream_Trailer;

/// Pieces that go at once.
const _group = 16;

/// Sends a byte stream, just like LocalParticipant.streamBytes. That waits for three answers from
/// Windows after every 15 KB, which took half a minute for 2 MB while the app was drawing videos.
/// This sends several pieces before it waits.
Future<void> sendFileStream(
  Room room,
  Uint8List bytes, {
  required String id,
  required String topic,
  required String name,
  required String type,
  required Map<String, String> attributes,
  String? to,
  void Function(double progress)? onProgress,
}) async {
  Future<void> send({
    DataStream_Header? header,
    DataStream_Chunk? chunk,
    DataStream_Trailer? trailer,
  }) => room.engine.sendDataPacket(
    DataPacket(
      destinationIdentities: [?to],
      streamHeader: header,
      streamChunk: chunk,
      streamTrailer: trailer,
    ),
    reliability: Reliability.reliable,
  );

  await send(
    header: DataStream_Header(
      streamId: id,
      timestamp: Int64(DateTime.now().millisecondsSinceEpoch),
      topic: topic,
      mimeType: type,
      totalLength: Int64(bytes.length),
      attributes: attributes.entries,
      byteHeader: DataStream_ByteHeader(name: name),
    ),
  );
  try {
    final pieces = (bytes.length / kStreamChunkSize).ceil();
    for (var first = 0; first < pieces; first += _group) {
      await room.engine.waitForBufferStatusLow(Reliability.reliable);
      final end = first + _group < pieces ? first + _group : pieces;
      await Future.wait([
        for (var i = first; i < end; i++)
          send(
            chunk: DataStream_Chunk(
              streamId: id,
              chunkIndex: Int64(i),
              content: Uint8List.sublistView(
                bytes,
                i * kStreamChunkSize,
                i + 1 < pieces ? (i + 1) * kStreamChunkSize : bytes.length,
              ),
            ),
          ),
      ]);
      onProgress?.call(end / pieces);
    }
  } finally {
    await send(trailer: DataStream_Trailer(streamId: id)); // else the others would wait on
  }
}
