import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';

import 'chat_files.dart';

/// A file to send. Without [bytes] if it is too large.
typedef PickedFile = ({String name, Uint8List? bytes, int size});

final _random = Random.secure();
String newFileId() =>
    [for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join();

Future<List<PickedFile>> pickFiles() async =>
    readFiles([for (final file in await openFiles()) file.path]);

Future<List<PickedFile>> readFiles(List<String> paths) async {
  final files = <PickedFile>[];
  for (final path in paths) {
    final file = File(path);
    final name = file.uri.pathSegments.last;
    try {
      final size = await file.length();
      files.add((name: name, bytes: size <= maxFile ? await file.readAsBytes() : null, size: size));
    } on FileSystemException {
      files.add((name: name.isEmpty ? path : name, bytes: null, size: 0)); // a folder
    }
  }
  return files;
}

/// Asks where to save it. Returns null if nobody chose a place, or whether it worked.
Future<bool?> saveFile(ChatFile file) async {
  final place = await getSaveLocation(suggestedName: file.name);
  if (place == null) return null;
  try {
    await File(place.path).writeAsBytes(file.bytes!);
  } on FileSystemException {
    return false;
  }
  if (Platform.isWindows) {
    try {
      // Like a browser, so that Windows warns before it opens a program from someone else.
      await File('${place.path}:Zone.Identifier').writeAsString('[ZoneTransfer]\r\nZoneId=3\r\n');
    } on FileSystemException {
      // Not possible on every drive.
    }
  }
  return true;
}
