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
  'wrong_password': 'That is not the team password.',
  'too_many_attempts': 'Too many wrong passwords. Please wait 15 minutes and try again.',
  'unknown_meeting': 'This meeting link is not valid. Check that you copied all of it.',
  'bad_name': 'Please enter a name of up to 40 characters.',
  'bad_email': 'One of the email addresses is not valid.',
  'bad_email_count': 'Enter between 1 and 5 email addresses.',
  'too_many_invites': 'Too many invites were sent today. Copy the link and send it yourself.',
  'email_not_set_up': 'Email is not set up on the server yet. Copy the link and send it yourself.',
  'not_configured': 'Raza is not set up on the server yet.',
};

const _wrong = RazaException('Something went wrong. Please try again.');

/// A Raza meeting link. Only Raza's own address is accepted, and this computer for development.
class MeetingLink {
  const MeetingLink(this.server, this.meeting);

  final Uri server;
  final String meeting;

  static final live = Uri.parse('https://raza.huzaifakhan.com');

  static MeetingLink? parse(String text) {
    final uri = Uri.tryParse(text.trim());
    // From the website's "Open in the app" button.
    if (uri != null && uri.isScheme('raza') && uri.host == 'm') {
      return parse('${live.origin}/m${uri.path}');
    }
    final id = uri == null ? null : RegExp(r'^/m/([0-9a-f]{40})/?$').firstMatch(uri.path)?.group(1);
    if (uri == null || id == null) return null;
    final local = uri.scheme == 'http' && uri.host == 'localhost';
    if (!uri.isScheme('https') && !local || uri.origin != live.origin && !local) return null;
    return MeetingLink(Uri.parse(uri.origin), id);
  }

  @override
  bool operator ==(Object other) =>
      other is MeetingLink && other.server.origin == server.origin && other.meeting == meeting;

  @override
  int get hashCode => Object.hash(server.origin, meeting);

  @override
  String toString() => '${server.origin}/m/$meeting';
}

/// Stays the same while the app runs, so rejoining does not use up a second place.
final _tab = _randomId();

Future<({String url, String token})> joinMeeting(MeetingLink link, String name) async =>
    switch (await _post(link.server, 'join', {
      'meeting': link.meeting,
      'name': name,
      'tab': _tab,
    })) {
      {'url': final String url, 'token': final String token} => (url: url, token: token),
      _ => throw _wrong,
    };

/// Needs the shared team password.
Future<MeetingLink> createMeeting(Uri server, String password) async =>
    switch (await _post(server, 'create', {'password': password})) {
      {'meeting': final String meeting} => MeetingLink(server, meeting),
      _ => throw _wrong,
    };

/// Emails the link. Returns the addresses it could not be sent to.
Future<List<String>> sendInvites(MeetingLink link, String name, List<String> emails) async =>
    switch (await _post(link.server, 'invite', {
      'meeting': link.meeting,
      'name': name,
      'emails': emails,
    })) {
      {'failed': final List<Object?> failed} => failed.whereType<String>().toList(),
      _ => throw _wrong,
    };

Future<Object?> _post(Uri server, String endpoint, Map<String, Object?> body) async {
  final http.Response response;
  try {
    response = await http
        .post(
          server.replace(path: '/api/$endpoint.php'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode(body),
        )
        .timeout(const Duration(seconds: 20));
  } on Exception {
    throw const RazaException('Could not reach Raza. Check your internet connection.');
  }
  Object? data;
  try {
    data = jsonDecode(response.body);
  } on FormatException {
    // Handled below.
  }
  if (response.statusCode == 200) return data;
  final message = _messages[data is Map ? data['error'] : null];
  throw message == null ? _wrong : RazaException(message);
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
