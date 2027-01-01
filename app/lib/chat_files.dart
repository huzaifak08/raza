import 'dart:convert';
import 'dart:typed_data';

// What website and app users send each other for the chat, besides plain messages (topic "chat").
// Must stay the same as in src/chatFiles.ts, which explains it.

const askTopic = 'chat-ask';
const fileTopic = 'chat-file';
const historyTopic = 'chat-history';

const maxFile = 10000000;
const maxMessage = 2000;
const maxHistorySize = 3000000;
const _maxHistory = 200;

/// Pictures up to this size from before someone joined are fetched without asking.
const fetchByItself = 2000000;

/// [offered]: someone in the call has it. [moving]: on its way, in or out.
enum FileState { offered, moving, ready, failed }

class ChatFile {
  ChatFile({
    required this.id,
    required String name,
    required this.type,
    required this.size,
    this.state = FileState.offered,
    this.bytes,
  }) : name = cleanName(name);

  final String id;
  final String name;
  final String type;
  final int size;
  FileState state;

  /// From 0 to 1, while moving.
  double progress = 0;
  Uint8List? bytes;

  bool get isPicture => pictureTypes.containsValue(type);
}

/// The website shows these too, and no others.
const pictureTypes = {
  'png': 'image/png',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'bmp': 'image/bmp',
};

String typeOf(String name) =>
    pictureTypes[name.split('.').last.toLowerCase()] ?? 'application/octet-stream';

final _unsafe = RegExp('[\\\\/:*?"<>|\u0000-\u001f\u007f\u200e\u200f\u202a-\u202e\u2066-\u2069]');

/// A name that is safe to save, and cannot hide what kind of file it is.
String cleanName(String name) {
  final clean = name.replaceAll(_unsafe, '_').trim();
  final end = RegExp(r'\.[^.]{1,10}$').firstMatch(clean)?[0] ?? '';
  final start = clean.substring(0, clean.length - end.length);
  final short = (start.length > 100 ? start.substring(0, 100) : start) + end;
  return short.isEmpty ? 'file' : short;
}

String sizeText(int bytes) => bytes < 1000
    ? '$bytes B'
    : bytes < 1000000
    ? '${(bytes / 1000).round()} KB'
    : '${(bytes / 1000000).toStringAsFixed(1)} MB';

/// Asks for the earlier messages, or for the [file] with that id.
List<int> writeAsk({String? file}) =>
    utf8.encode(jsonEncode(file == null ? {'history': true} : {'file': file}));

/// What someone asks for, or null if it is not from Raza.
({bool history, String? file})? readAsk(List<int> data) {
  try {
    return switch (jsonDecode(utf8.decode(data))) {
      {'history': true} => (history: true, file: null),
      {'file': final String id} => (history: false, file: id),
      _ => null,
    };
  } on FormatException {
    return null;
  }
}

/// A message from before this person joined.
typedef EarlierMessage = ({
  String from,
  String name,
  String colour,
  String text,
  Duration ago,
  ChatFile? file,
});

List<int> writeHistory(List<EarlierMessage> messages) => utf8.encode(
  jsonEncode([
    for (final m in messages.skip(
      messages.length > _maxHistory ? messages.length - _maxHistory : 0,
    ))
      {
        'from': m.from,
        'name': m.name,
        'colour': m.colour,
        'text': m.text,
        // Not the time, because clocks differ.
        'ago': m.ago.inMilliseconds,
        if (m.file case final file?)
          'file': {'id': file.id, 'name': file.name, 'type': file.type, 'size': file.size},
      },
  ]),
);

List<EarlierMessage> readHistory(List<int> data) {
  final Object? list;
  try {
    list = jsonDecode(utf8.decode(data));
  } on FormatException {
    return [];
  }
  if (list is! List) return [];
  return [
    for (final item in list.skip(list.length > _maxHistory ? list.length - _maxHistory : 0))
      if (item case {'from': final String from, 'text': final String text})
        if (_readFile(item['file']) case final file when file != null || text.trim().isNotEmpty)
          (
            from: from,
            name: switch (item['name']) {
              final String name => name.length > 100 ? name.substring(0, 100) : name,
              _ => '',
            },
            colour: '${item['colour']}',
            text: text.length > maxMessage ? text.substring(0, maxMessage) : text,
            ago: switch (item['ago']) {
              final num ago when ago > 0 => Duration(milliseconds: ago.round()),
              _ => Duration.zero,
            },
            file: file,
          ),
  ];
}

ChatFile? _readFile(Object? given) => switch (given) {
  {
    'id': final String id,
    'name': final String name,
    'type': final String type,
    'size': final int size,
  }
      when size >= 0 && size <= maxFile =>
    ChatFile(id: id, name: name, type: type, size: size),
  _ => null,
};
