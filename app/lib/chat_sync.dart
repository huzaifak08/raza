import 'dart:async';
import 'dart:typed_data';

import 'package:livekit_client/livekit_client.dart' hide ChatMessage;

import 'chat.dart';
import 'chat_files.dart';

/// How long to wait for an answer before asking the next person.
const _answerWithin = Duration(seconds: 4);

/// Small enough to show how far it is.
const _piece = 120000;

/// Sends and gets the chat's files, and the messages from before this person joined. They go
/// straight to the people in the call. The same as in src/useChat.ts.
class ChatSync {
  ChatSync(this._room, this._chat, {required this.onFile, this.log}) {
    _room
      ..registerByteStreamHandler(fileTopic, _onFile)
      ..registerByteStreamHandler(historyTopic, _onHistory);
  }

  final Room _room;
  final Chat _chat;

  /// Shows a file that begins to arrive.
  final void Function(RemoteParticipant from, {ChatFile? file}) onFile;
  final void Function(Map<String, Object?> event)? log;

  /// Files go one after another, so that they do not slow each other down.
  Future<void> _sending = Future.value();
  Future<void> _fetching = Future.value();

  /// Who was asked for the earlier messages.
  ({String from, Completer<List<EarlierMessage>> answer})? _history;

  /// Completed when a file that was asked for begins to arrive.
  final Map<String, Completer<bool>> _starts = {};
  bool _closed = false;

  void close() => _closed = true;

  LocalParticipant? get _me => _room.localParticipant;

  void send(ChatFile file) {
    file.state = FileState.moving;
    _chat.changed();
    _queue(file);
  }

  /// To everyone, or only to the person who asked.
  void _queue(ChatFile file, {String? to}) {
    _sending = _sending.then((_) async {
      final bytes = file.bytes;
      final me = _me;
      if (bytes == null || _closed) return;
      try {
        if (me == null || _room.connectionState != ConnectionState.connected) {
          throw StateError('not connected');
        }
        final writer = await me.streamBytes(
          StreamBytesOptions(
            topic: fileTopic,
            name: file.name,
            mimeType: file.type,
            attributes: {'id': file.id},
            totalSize: bytes.length,
            destinationIdentities: [?to],
          ),
        );
        try {
          for (var at = 0; at < bytes.length; at += _piece) {
            final end = at + _piece < bytes.length ? at + _piece : bytes.length;
            await writer.write(Uint8List.sublistView(bytes, at, end));
            if (to == null) _progress(file, end / bytes.length);
          }
        } finally {
          await writer.close();
        }
        log?.call({'event': 'file-sent', 'name': file.name, 'size': bytes.length});
        if (to == null) file.state = FileState.ready;
      } catch (error) {
        log?.call({'event': 'file-problem', 'error': '$error'});
        if (to == null) file.state = FileState.failed;
      }
      if (!_closed) _chat.changed();
    });
  }

  void _progress(ChatFile file, double progress) {
    if (progress - file.progress < 0.04 || _closed) return;
    file.progress = progress;
    _chat.changed();
  }

  Future<void> _onFile(ByteStreamReader reader, String identity) async {
    final info = reader.info;
    final id = info?.attributes['id'];
    final from = _room.remoteParticipants[identity];
    if (_closed || info == null || id == null || from == null) return;
    if (info.size < 0 || info.size > maxFile) return;
    var file = _chat.fileWith(id);
    final asked = _starts.remove(id);
    if (file != null) {
      if (file.bytes != null || file.state == FileState.moving && asked == null) return;
      file
        ..state = FileState.moving
        ..progress = 0;
      _chat.changed();
    } else {
      file = ChatFile(
        id: id,
        name: info.name,
        type: info.mimeType,
        size: info.size,
        state: FileState.moving,
      );
      onFile(from, file: file);
    }
    asked?.complete(true);
    try {
      final data = await _read(reader, file.size, (progress) => _progress(file!, progress));
      file
        ..bytes = data
        ..state = FileState.ready;
      log?.call({'event': 'file', 'name': file.name, 'size': data.length});
    } catch (error) {
      log?.call({'event': 'file-problem', 'error': '$error'});
      file.state = FileState.failed;
    }
    if (!_closed) _chat.changed();
  }

  static Future<Uint8List> _read(
    ByteStreamReader reader,
    int size, [
    void Function(double progress)? onProgress,
  ]) async {
    final data = BytesBuilder();
    await for (final part in reader) {
      data.add(part.content);
      if (data.length > size) throw StateError('more than announced');
      if (size > 0) onProgress?.call(data.length / size);
    }
    if (data.length < size) throw StateError('not complete');
    return data.takeBytes();
  }

  /// Gets a file from someone who has it, or sends an own one again.
  void fetch(ChatMessage message) {
    final file = message.file;
    if (file == null || file.state == FileState.moving) return;
    file.progress = 0;
    if (file.bytes != null) return send(file);
    file.state = FileState.moving;
    _chat.changed();
    _fetching = _fetching.then((_) async {
      final people = [
        ..._others.where((p) => p == message.from),
        ..._others.where((p) => p != message.from),
      ];
      for (final person in people) {
        final start = _starts[file.id] = Completer<bool>();
        if (await _ask(person, writeAsk(file: file.id), start.future) ?? false) return;
      }
      _starts.remove(file.id);
      if (_closed) return;
      file.state = FileState.failed;
      _chat.changed();
    });
  }

  /// The one who is here the longest first.
  List<String> get _others => [
    for (final p
        in _room.remoteParticipants.values.toList()
          ..sort((a, b) => a.joinedAt.compareTo(b.joinedAt)))
      p.identity,
  ];

  /// Older versions of Raza do not answer.
  Future<T?> _ask<T>(String person, List<int> ask, Future<T> answer, {bool again = false}) async {
    void publish([Timer? _]) {
      final me = _me;
      if (me == null || _closed) return;
      unawaited(
        me
            .publishData(ask, reliable: true, topic: askTopic, destinationIdentities: [person])
            .catchError((Object _) {}),
      );
    }

    publish();
    // Right after joining, the other side may not know yet who is asking, and then drops it.
    final timer = again ? Timer.periodic(const Duration(milliseconds: 700), publish) : null;
    try {
      return await answer.timeout(_answerWithin);
    } on TimeoutException {
      return null;
    } finally {
      timer?.cancel();
    }
  }

  /// Someone asks for a file, or for what was said before they joined.
  Future<void> answer(String person, List<int> data) async {
    final ask = readAsk(data);
    if (ask == null) return;
    if (ask.file case final id?) {
      if (_chat.fileWith(id) case final file?) _queue(file, to: person);
      return;
    }
    try {
      await _me?.sendBytes(
        writeHistory(_chat.history()),
        options: SendBytesOptions(topic: historyTopic, destinationIdentities: [person]),
      );
    } catch (error) {
      log?.call({'event': 'history-problem', 'error': '$error'});
    }
  }

  Future<void> askHistory() async {
    final joined = DateTime.now();
    for (final person in _others) {
      final answer = Completer<List<EarlierMessage>>();
      _history = (from: person, answer: answer);
      final given = await _ask(person, writeAsk(), answer.future, again: true);
      if (_closed) return;
      if (given == null || given.isEmpty) continue;
      log?.call({'event': 'history', 'messages': given.length});
      for (final message in _chat.addEarlier(given, joined: joined, me: _me?.identity ?? '')) {
        final file = message.file;
        if (file != null && file.isPicture && file.size <= fetchByItself) fetch(message);
      }
      return;
    }
  }

  Future<void> _onHistory(ByteStreamReader reader, String identity) async {
    final history = _history;
    final size = reader.info?.size ?? -1;
    if (history?.from != identity || size < 0 || size > maxHistorySize) return;
    try {
      final data = await _read(reader, size);
      if (!history!.answer.isCompleted) history.answer.complete(readHistory(data));
    } catch (_) {
      // They left just now. The next person is asked.
    }
  }
}
