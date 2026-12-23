import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:raza/api.dart';
import 'package:raza/main.dart';
import 'package:raza/pointing.dart';

void main() {
  final id = 'a1' * 20;

  test('accepts only links to Raza meetings', () {
    expect(MeetingLink.parse(' https://raza.huzaifakhan.com/m/$id \n')?.meeting, id);
    expect(MeetingLink.parse('http://localhost:8088/m/$id')?.server.port, 8088);
    for (final bad in [
      '',
      'hello',
      'https://raza.huzaifakhan.com/',
      'http://raza.huzaifakhan.com/m/$id',
      'https://raza.huzaifakhan.com.evil.example/m/$id',
      'https://raza.huzaifakhan.com@evil.example/m/$id',
      'https://raza.huzaifakhan.com/m/${id}0',
    ]) {
      expect(MeetingLink.parse(bad), isNull, reason: bad);
    }
  });

  test('reads the website\'s cursor messages and ignores anything else', () {
    Pointing? read(String text) => Pointing.read(utf8.encode(text));
    final move = read('{"type":"move","x":0.25,"y":1}')!;
    expect((move.type, move.x, move.y), (PointingType.move, 0.25, 1.0));
    expect(read('{"type":"ping","x":0,"y":0}')?.type, PointingType.ping);
    expect(read('{"type":"leave"}')?.type, PointingType.leave);
    for (final bad in [
      '',
      '[]',
      '3',
      '{"type":"move"}',
      '{"type":"move","x":2,"y":0}',
      '{"type":"x","x":0,"y":0}',
      '{"type":"move","x":"0","y":0}',
    ]) {
      expect(read(bad), isNull, reason: bad);
    }
    expect(Pointing.read([0xff, 0xfe]), isNull);
  });

  testWidgets('asks for a whole link', (tester) async {
    await tester.pumpWidget(const RazaApp());
    await tester.tap(find.text('Join meeting'));
    await tester.pump();
    expect(find.textContaining('Paste a whole Raza meeting link'), findsOneWidget);
  });
}
