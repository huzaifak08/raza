import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// A message that can be shown to the person using the app.
class RazaException implements Exception {
  const RazaException(this.message, {this.passing = false});
  final String message;

  /// It may work a moment later: no connection, or a server with a hiccup.
  final bool passing;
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
  'declined': 'You were not let in.',
  'full': 'This meeting is full. At most 3 people can join.',
  'update_app': 'This version of Raza is too old. Please update the app.',
};

const _wrong = RazaException('Something went wrong. Please try again.', passing: true);

/// A Raza meeting link. Only Raza's own address is accepted, and this computer for development.
class MeetingLink {
  const MeetingLink(this.server, this.meeting, {this.pass = ''});

  final Uri server;
  final String meeting;

  /// From an email invite, or from making the meeting: with it, someone comes in without asking.
  /// Never part of the text, so that nobody passes it on with the link.
  final String pass;

  static final live = Uri.parse('https://raza.huzaifakhan.com');

  static MeetingLink? parse(String text) {
    final uri = Uri.tryParse(text.trim());
    // From the website's "Open in the app" button.
    if (uri != null && uri.isScheme('raza') && uri.host == 'm') {
      return parse('${live.origin}/m${uri.path}#${uri.fragment}');
    }
    final id = uri == null ? null : RegExp(r'^/m/([0-9a-f]{40})/?$').firstMatch(uri.path)?.group(1);
    if (uri == null || id == null) return null;
    final local = uri.scheme == 'http' && uri.host == 'localhost';
    if (!uri.isScheme('https') && !local || uri.origin != live.origin && !local) return null;
    final pass = RegExp(r'^\d{1,10}-[0-9a-f]{20}$').stringMatch(uri.fragment) ?? '';
    return MeetingLink(Uri.parse(uri.origin), id, pass: pass);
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

// Seconds are long for someone who waits, and short for the server. The same as on the website.
const _askEvery = Duration(seconds: 2);
const _giveUpAfter = Duration(minutes: 5);

/// Someone who may have to be let in.
class Waiting {
  /// Whether the people in the meeting are being asked.
  final ValueNotifier<bool> asking = ValueNotifier(false);
  final _cancelled = Completer<void>();
  bool get cancelled => _cancelled.isCompleted;
  void cancel() {
    if (!cancelled) _cancelled.complete();
  }
}

/// `pass` is a new one, or empty. For someone without a pass, this takes until the people in the
/// meeting let them in.
Future<({String url, String token, String pass})> joinMeeting(
  MeetingLink link,
  String name,
  Waiting waiting,
) async {
  final asked = Stopwatch()..start();
  while (true) {
    try {
      final answer = await _post(link.server, 'join', {
        'meeting': link.meeting,
        'name': name,
        'tab': _tab,
        'pass': link.pass,
        'waits': true,
      });
      if (waiting.cancelled) throw const RazaException('');
      switch (answer) {
        case {'url': final String url, 'token': final String token}:
          final pass = answer['pass'];
          return (url: url, token: token, pass: pass is String ? pass : '');
        case {'waiting': true}:
          waiting.asking.value = true;
        default:
          throw _wrong;
      }
    } on RazaException catch (error) {
      if (!waiting.asking.value || waiting.cancelled || !error.passing) rethrow;
    }
    if (asked.elapsed > _giveUpAfter) {
      throw const RazaException('Nobody answered. You can ask again.');
    }
    await Future.any([Future<void>.delayed(_askEvery), waiting._cancelled.future]);
    if (waiting.cancelled) throw const RazaException('');
  }
}

/// Lets someone in who wants to join, or not.
Future<void> answerPerson(MeetingLink link, String id, {required bool ok}) =>
    _post(link.server, 'admit', {'meeting': link.meeting, 'pass': link.pass, 'id': id, 'ok': ok});

/// Needs the shared team password.
Future<MeetingLink> createMeeting(Uri server, String password) async =>
    switch (await _post(server, 'create', {'password': password})) {
      {'meeting': final String meeting, 'pass': final String pass} => MeetingLink(
        server,
        meeting,
        pass: pass,
      ),
      _ => throw _wrong,
    };

/// Emails the link. Returns the addresses it could not be sent to.
Future<List<String>> sendInvites(MeetingLink link, String name, List<String> emails) async =>
    switch (await _post(link.server, 'invite', {
      'meeting': link.meeting,
      'name': name,
      'emails': emails,
      'pass': link.pass,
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
    throw const RazaException(
      'Could not reach Raza. Check your internet connection.',
      passing: true,
    );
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
