import 'dart:convert';
import 'dart:math';

import 'package:http/http.dart' as http;

/// A message that can be shown to the person using the app.
class RazaException implements Exception {
  const RazaException(this.message);
  final String message;
  @override
  String toString() => message;
}

const _messages = {
  'unknown_meeting': 'This meeting link is not valid. Check that you copied all of it.',
  'bad_name': 'Please enter a name of up to 40 characters.',
  'not_configured': 'Raza is not set up on the server yet.',
};

/// A Raza meeting link. Only Raza's own address is accepted, and this computer for development.
class MeetingLink {
  const MeetingLink(this.server, this.meeting);

  final Uri server;
  final String meeting;

  static MeetingLink? parse(String text) {
    final uri = Uri.tryParse(text.trim());
    final id = uri == null ? null : RegExp(r'^/m/([0-9a-f]{40})/?$').firstMatch(uri.path)?.group(1);
    if (uri == null || id == null) return null;
    final live = uri.scheme == 'https' && uri.host == 'raza.huzaifakhan.com' && uri.port == 443;
    final local = uri.scheme == 'http' && uri.host == 'localhost';
    if (!live && !local) return null;
    return MeetingLink(Uri(scheme: uri.scheme, host: uri.host, port: uri.port), id);
  }
}

/// Stays the same while the app runs, so rejoining does not use up a second place.
final _tab = _randomId();

Future<({String url, String token})> joinMeeting(MeetingLink link, String name) async {
  final http.Response response;
  try {
    response = await http
        .post(
          link.server.replace(path: '/api/join.php'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({'meeting': link.meeting, 'name': name, 'tab': _tab}),
        )
        .timeout(const Duration(seconds: 15));
  } on Exception {
    throw const RazaException('Could not reach Raza. Check your internet connection.');
  }
  Object? data;
  try {
    data = jsonDecode(response.body);
  } on FormatException {
    // Handled below.
  }
  if (response.statusCode == 200 && data is Map) {
    final url = data['url'], token = data['token'];
    if (url is String && token is String) return (url: url, token: token);
  }
  throw RazaException(
    _messages[data is Map ? data['error'] : null] ?? 'Something went wrong. Please try again.',
  );
}

/// A random UUID, like crypto.randomUUID() in the browser.
String _randomId() {
  final random = Random.secure();
  final bytes = List.generate(16, (_) => random.nextInt(256));
  bytes[6] = bytes[6] & 0x0f | 0x40;
  bytes[8] = bytes[8] & 0x3f | 0x80;
  final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}
