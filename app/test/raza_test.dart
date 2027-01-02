import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' show ConnectionQuality, MediaDevice;
import 'package:material_ui/material_ui.dart';
import 'package:raza/alone.dart';
import 'package:raza/api.dart';
import 'package:raza/call.dart';
import 'package:raza/chat.dart';
import 'package:raza/chat_files.dart';
import 'package:raza/connection.dart';
import 'package:raza/door.dart';
import 'package:raza/home.dart';
import 'package:raza/invite.dart';
import 'package:raza/island_view.dart';
import 'package:raza/main.dart';
import 'package:raza/offscreen.dart';
import 'package:raza/pointing.dart';
import 'package:raza/pre_join.dart';
import 'package:raza/recent_emails.dart';
import 'package:raza/recent_meetings.dart';
import 'package:raza/recent_meetings_view.dart';
import 'package:raza/screen_quality.dart';
import 'package:raza/settings.dart';
import 'package:raza/upload_speed.dart';
import 'package:raza/shared_screen.dart';
import 'package:raza/theme.dart';
import 'package:raza/update_dialog.dart';
import 'package:raza/updates.dart';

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

  test('sends the screen no faster than the slowest viewer can receive', () {
    expect(screenBitrate([]), 4000000);
    expect(screenBitrate([50, 5.8]), 4000000);
    expect(screenBitrate([50, 2]), 1400000);
    expect(screenBitrate([50, null]), 1400000); // not measured yet
    expect(screenBitrate([0]), 500000);
    // 2 Mbps viewers who joined later, and measured only what the video had left over for them.
    expect(screenBitrate([0.3], now: 4000000), 1610000);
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

  test('writes cursor messages the website can read', () {
    expect(
      utf8.decode(const Pointing(PointingType.ping, 0.5, 1).write()),
      '{"type":"ping","x":0.5,"y":1.0}',
    );
    expect(utf8.decode(const Pointing(PointingType.leave).write()), '{"type":"leave"}');
  });

  test('reads where the cursors are in the video already', () {
    expect(overlayOf('0,0,1,1'), const Rect.fromLTWH(0, 0, 1, 1));
    expect(overlayOf('0.1,0.2,0.5,0.5'), const Rect.fromLTWH(0.1, 0.2, 0.5, 0.5));
    for (final none in [null, '', 'off', '1,2,3', '0,0,1,x', '0,0,1,Infinity']) {
      expect(overlayOf(none), isNull, reason: none);
    }
  });

  test('works out the speed of a download', () {
    // 1 MB in 1 s, steady: 8 Mbps.
    final steady = [for (var i = 1; i <= 100; i++) (micros: i * 10000, bytes: i * 10000)];
    expect(speedOf(steady, 1000000), closeTo(8, 0.01));
    expect(speedOf([], 1000000), isNull);
    expect(speedOf([(micros: 5, bytes: 500000)], 500000), 50); // too fast to tell
    expect(speedOf([(micros: 5, bytes: 100000)], 500000), isNull); // cut off
  });

  test('shows the same signal as the website', () {
    expect(connectionOf(ConnectionQuality.unknown, null), isNull);
    expect(connectionOf(ConnectionQuality.excellent, '50.0'), (
      strength: Strength.strong,
      speed: '50+ Mbps',
    ));
    expect(connectionOf(ConnectionQuality.excellent, '3.24'), (
      strength: Strength.normal,
      speed: '3.2 Mbps',
    ));
    expect(connectionOf(ConnectionQuality.poor, '20'), (strength: Strength.weak, speed: '20 Mbps'));
    expect(connectionOf(ConnectionQuality.good, 'rubbish'), (
      strength: Strength.normal,
      speed: null,
    ));
  });

  test('updates only to a newer version', () {
    expect(isNewer('0.2.10', '0.2.9'), isTrue);
    expect(isNewer('1.0.0', '0.9.9'), isTrue);
    for (final (a, b) in [('0.2.9', '0.2.9'), ('0.2.8', '0.2.9'), ('x', '0.2.9'), ('1', '0.2.9')]) {
      expect(isNewer(a, b), isFalse, reason: '$a, $b');
    }
  });

  test('finds and downloads the newest version, but not a broken one', () async {
    HttpOverrides.global = null; // the other tests block the network
    final setup = List.filled(300000, 7);
    var latest = '1.0.60';
    var hash = '${sha256.convert(setup)}';
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) {
      final path = request.uri.path;
      if (path == '/latest/download/update.json') {
        request.response.write(jsonEncode({'version': latest, 'sha256': hash}));
      } else if (path == '/download/v$latest/raza-setup.exe') {
        request.response.add(setup);
      } else {
        request.response.statusCode = 404;
      }
      request.response.close();
    });
    final started = <String>[];
    Updates create(String current) => Updates(
      current: current,
      releases: 'http://localhost:${server.port}',
      fromStore: false,
      supported: true,
      start: (program, arguments) async {
        started.add(program);
        throw ProcessException(program, arguments, 'Only a test'); // or it would end the test
      },
    );

    final same = create('1.0.60');
    expect(await same.check(), CheckResult.upToDate);
    expect(same.newest, isNull);

    final old = create('1.0.54');
    await old.check();
    expect(old.newest, '1.0.60');
    latest = '1.0.61'; // released while the app was open
    await old.check();
    expect(old.newest, '1.0.61');
    await old.install();
    expect(await File(started.single).readAsBytes(), setup);
    await File(started.single).parent.delete(recursive: true);

    hash = '0' * 64;
    final broken = create('1.0.54');
    await broken.check();
    await broken.install();
    expect((broken.failed, broken.installing, started.length), (true, false, 1));
  });

  testWidgets('asks to update once, and keeps a button after Later', (tester) async {
    final opened = <String>[];
    var inStore = false;
    var storeOpens = true;
    final updates = Updates(
      current: '1.0.54',
      fromStore: true,
      supported: true,
      open: (page) async {
        opened.add('$page');
        return storeOpens;
      },
    );
    var cancelled = false;
    var installation = Completer<int>();
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('raza/window');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'hasStoreUpdate') return inStore;
      if (call.method == 'installStoreUpdate') return installation.future;
      if (call.method == 'cancelStoreUpdate') cancelled = true;
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    await tester.binding.setSurfaceSize(const Size(1400, 1200));
    await tester.pumpWidget(
      MaterialApp(
        theme: razaTheme,
        home: Column(
          children: [
            Material(child: UpdateButton(updates)),
            Expanded(
              child: Home(updates: updates, settings: Settings.load(), onMeeting: (_) {}),
            ),
          ],
        ),
      ),
    );

    // The icon is always there, and answers when there is nothing new.
    await tester.tap(find.byTooltip('Check for updates'));
    await tester.pumpAndSettle();
    expect(find.text('You have the newest version.'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    expect(find.text('You have the newest version.'), findsNothing);

    inStore = true;
    await tester.tap(find.byTooltip('Check for updates'));
    await tester.pumpAndSettle();
    expect(find.text('Update now'), findsOneWidget); // one pop-up, not two
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    await updates.check(); // after a call
    await tester.pumpAndSettle();
    expect(find.text('Update now'), findsNothing);

    await tester.tap(find.text('Update'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Update now'));
    await tester.pump();
    expect(find.text('Waiting for Windows…'), findsOneWidget);
    await messenger.handlePlatformMessage(
      'raza/window',
      const StandardMethodCodec().encodeMethodCall(const MethodCall('storeProgress', 40)),
      (_) {},
    );
    await tester.pump();
    expect(find.text('Downloading… 40%'), findsOneWidget);
    installation.complete(4); // said no to Windows
    await tester.pumpAndSettle();
    expect((opened.length, updates.installing), (0, false));

    installation = Completer()..complete(5);
    await tester.tap(find.text('Update now'));
    await tester.pumpAndSettle();
    expect(opened.single, startsWith('ms-windows-store://pdp/'));
    expect(find.textContaining('Press Update there'), findsOneWidget);

    storeOpens = false;
    installation = Completer()..complete(5);
    await tester.tap(find.text('Update now'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Could not open the Store'), findsOneWidget);

    installation = Completer();
    await tester.tap(find.text('Update now'));
    await tester.pump();
    await tester.tap(find.text('Later'));
    await tester.pumpAndSettle();
    expect((cancelled, updates.installing), (true, false));
  });

  test('shows how long the meeting takes', () {
    expect(durationText(const Duration(seconds: 65)), '01:05');
    expect(durationText(const Duration(hours: 1, minutes: 2, seconds: 3)), '1:02:03');
  });

  testWidgets('asks for a whole link, then for a name', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1100, 740));
    await tester.pumpWidget(const RazaApp());
    await tester.tap(find.text('Join'));
    await tester.pump();
    expect(find.textContaining('Paste a whole Raza meeting link'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'https://raza.huzaifakhan.com/m/$id');
    await tester.tap(find.text('Join'));
    await tester.pumpAndSettle();
    expect(find.text('Ready to join?'), findsOneWidget);
    expect(find.text('Camera is off'), findsOneWidget);
  });

  testWidgets('shows messages in the chat', (tester) async {
    final sent = <String>[];
    final chat = Chat(send: (text) async => sent.add(text), sendFile: (_) {}, fetch: (_) {});
    void receive(String text) =>
        chat.add(from: 'b', name: 'Bina', colour: Colors.green, mine: false, text: text);
    receive('See https://example.com.');
    expect((chat.unread, chat.peek?.text), (1, 'See https://example.com.'));
    chat.open = true;
    expect((chat.unread, chat.peek), (0, null));
    await tester.pumpWidget(
      MaterialApp(
        theme: razaTheme,
        home: Scaffold(
          body: ListenableBuilder(
            listenable: chat,
            builder: (_, _) => ChatPanel(chat: chat),
          ),
        ),
      ),
    );
    receive('Second');
    await tester.pump();
    expect(find.text('Bina'), findsOneWidget); // only once for both
    expect(find.text('Second'), findsOneWidget);
    await tester.enterText(find.byType(TextField), ' Hello ');
    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();
    expect(sent, ['Hello']);
    expect(chat.draft.text, isEmpty);
    await tester.pumpWidget(const SizedBox());
    chat.dispose();
  });

  test('reads and writes earlier messages and requests', () {
    expect(readAsk(writeAsk()), (history: true, file: null));
    expect(readAsk(writeAsk(file: 'x')), (history: false, file: 'x'));
    for (final bad in ['', '[]', '{"file":1}', 'null']) {
      expect(readAsk(utf8.encode(bad)), isNull);
      expect(readHistory(utf8.encode(bad)), isEmpty);
    }
    // As the website writes it.
    final given = readHistory(
      utf8.encode(
        '[{"from":"a","name":"Ali","colour":"#e5484d","text":"Hi سلام","ago":60000},'
        '{"from":"a","name":"Ali","colour":"red","text":"","ago":-5,'
        '"file":{"id":"1","name":"../a\u202egnp.exe","type":"text/html","size":5}},'
        '{"from":"a","text":"","file":{"id":"2","name":"b","type":"","size":99999999}},'
        '{"from":"a","text":" "},3,null]',
      ),
    );
    expect(given.length, 2);
    expect((given[0].text, given[0].ago), ('Hi سلام', const Duration(minutes: 1)));
    expect((given[1].file!.name, given[1].ago), ('.._a_gnp.exe', Duration.zero));
    expect(given[1].file!.isPicture, isFalse);
    final again = readHistory(writeHistory(given));
    expect((again[0].from, again[0].colour, again[1].file!.size), ('a', '#e5484d', 5));
    expect(cleanName('${'x' * 300}.pdf'), '${'x' * 100}.pdf');
    expect(cleanName(' '), 'file');
  });

  test('puts earlier messages above, without those that arrived twice', () {
    final chat = Chat(send: (_) async {}, sendFile: (_) {}, fetch: (_) {});
    chat.add(from: 'a', name: 'Ali', colour: Colors.red, mine: false, text: 'Live');
    EarlierMessage m(String from, String text, int seconds) => (
      from: from,
      name: from,
      colour: '#e5484d',
      text: text,
      ago: Duration(seconds: seconds),
      file: null,
    );
    final added = chat.addEarlier(
      [m('me', 'Mine', 90), m('a', 'Live', 60), m('a', 'Live', 0)],
      joined: DateTime.now(),
      me: 'me',
    );
    expect(added.length, 2); // the second "Live" is the one that is here
    expect(chat.messages.map((m) => (m.text, m.mine, m.earlier)), [
      ('Mine', true, true),
      ('Live', false, true),
      ('Live', false, false),
    ]);
    expect(chat.unread, 2);
    chat.dispose();
  });

  testWidgets('sends and shows files', (tester) async {
    final sent = <ChatFile>[];
    final fetched = <ChatMessage>[];
    final chat = Chat(send: (_) async {}, sendFile: sent.add, fetch: fetched.add)..open = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: razaTheme,
        home: Scaffold(
          body: ListenableBuilder(
            listenable: chat,
            builder: (_, _) => ChatPanel(chat: chat),
          ),
        ),
      ),
    );
    chat.choose([
      (name: 'notes.txt', bytes: Uint8List(1500), size: 1500),
      (name: 'film.mp4', bytes: null, size: 20000000),
      (name: 'folder', bytes: null, size: 0),
    ]);
    await tester.pump();
    expect(find.text('2 KB'), findsOne);
    expect(find.textContaining('film.mp4 is too large'), findsOne);
    expect(find.textContaining('folder is empty'), findsOne);
    await tester.tap(find.byTooltip('Send message'));
    await tester.pump();
    expect(sent.single.name, 'notes.txt');
    expect(chat.files, isEmpty);

    final file = ChatFile(id: '1', name: 'a.pdf', type: '', size: 9);
    chat.add(from: 'b', name: 'Bina', colour: Colors.green, mine: false, text: '', file: file);
    await tester.pump();
    await tester.tap(find.byTooltip('Download'));
    expect(fetched.single.file, file);
    file
      ..state = FileState.moving
      ..progress = 0.5;
    chat.changed();
    await tester.pump();
    expect(find.text('Receiving… 50%'), findsOne);
    await tester.pumpWidget(const SizedBox());
    chat.dispose();
  });

  testWidgets('pastes pictures from the clipboard', (tester) async {
    const channel = MethodChannel('raza/window');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => call.method == 'clipboardFiles' ? {'png': Uint8List(5)} : null,
    );
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final chat = Chat(send: (_) async {}, sendFile: (_) {}, fetch: (_) {})..open = true;
    await tester.pumpWidget(
      MaterialApp(
        theme: razaTheme,
        home: Scaffold(body: ChatPanel(chat: chat)),
      ),
    );
    await tester.showKeyboard(find.byType(TextField));
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyV);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(chat.files.single.name, 'Picture.png');
    await tester.pumpWidget(const SizedBox());
    chat.dispose();
  });

  testWidgets('asks someone who is alone, and leaves by itself 30 seconds later', (tester) async {
    final left = <bool>[];
    final alone = Alone(({required byItself}) async => left.add(byItself));
    await tester.pumpWidget(MaterialApp(home: AloneDialog(alone: alone)));

    alone.update(alone: true);
    await tester.pump(const Duration(minutes: 2));
    alone.update(alone: false); // someone came
    alone.update(alone: true);
    await tester.pump(const Duration(minutes: 2));
    expect(alone.left, isNull);
    await tester.pump(const Duration(minutes: 1));
    expect(alone.left, 30);
    await tester.pump(const Duration(seconds: 5));
    expect(alone.left, 25);
    await tester.pump();
    expect(find.text('Leaving automatically in 25 seconds'), findsOne);
    await tester.tap(find.text('Stay'));
    expect(alone.left, isNull);

    await tester.pump(const Duration(minutes: 3));
    expect(alone.left, 30); // asks again
    alone.update(alone: false);
    expect(alone.left, isNull);
    await tester.pump(const Duration(minutes: 5));
    expect(left, isEmpty);

    alone.update(alone: true);
    await tester.pump(const Duration(minutes: 3));
    await tester.pump(const Duration(seconds: 40));
    expect(left, [true]);
    alone.dispose();
  });

  test('tells what happened while the app is in the background', () {
    IslandPerson person(String name) => (
      id: name,
      name: name,
      colour: Colors.red,
      me: name == 'Me',
      mic: true,
      speaking: false,
      connection: null,
    );
    IslandStatus status({
      List<String> people = const ['Me'],
      String? presenter,
      bool presenting = false,
      bool reconnecting = false,
      int messages = 0,
      String? text,
      String? problem,
      bool mic = true,
    }) => (
      time: '00:10',
      people: [for (final name in people) person(name)],
      presenter: presenter,
      presenting: presenting,
      mic: mic,
      camera: false,
      cursors: true,
      busy: false,
      reconnecting: reconnecting,
      unread: 0,
      waiting: 0,
      message: text == null ? null : (name: 'Ali', colour: Colors.red, text: text),
      messages: messages,
      problem: problem,
    );
    final two = status(people: ['Me', 'Ali']);
    expect(newsBetween(two, two), isNull);
    expect(newsBetween(status(), two), 'Ali joined');
    expect(newsBetween(two, status()), 'Ali left');
    final presents = status(people: ['Me', 'Ali'], presenter: 'Ali');
    expect(newsBetween(two, presents), 'Ali is presenting');
    expect(newsBetween(presents, two), 'Ali stopped presenting');
    // Sharing yourself is no news.
    expect(newsBetween(status(), status(presenter: 'Me', presenting: true)), isNull);
    expect(newsBetween(status(presenter: 'Me', presenting: true), status()), isNull);
    expect(newsBetween(status(), status(messages: 1, text: 'Hello')), 'Ali: Hello');
    expect(newsBetween(status(), status(messages: 1)), isNull); // your own
    expect(newsBetween(status(), status(reconnecting: true)), startsWith('Connection lost'));
    expect(newsBetween(status(reconnecting: true), status()), 'Connected again');
    expect(newsBetween(status(), status(problem: 'No mic')), 'No mic');
    expect(newsBetween(status(), status(mic: false)), 'You are muted');
    expect(newsBetween(status(mic: false), status()), 'Your microphone is on');
  });

  test('lists the speakers, with the default one first', () {
    const found = [
      MediaDevice('a', 'Speakers', 'audiooutput', null),
      MediaDevice('b', 'Headphones', 'audiooutput', null),
    ];
    var chosen = '';
    List<(String, bool)> list({required bool withDefault, bool none = false}) {
      final items = deviceItems((
        title: 'Speaker',
        none: 'No speaker was found.',
        devices: () async => found,
        withDefault: withDefault,
        chosen: chosen,
        onChosen: (id) => chosen = id,
      ), none ? [] : found);
      return [
        for (final item in items.whereType<PopupMenuItem<VoidCallback>>())
          if (item.child case Row(:final children))
            (
              ((children[1] as Flexible).child as Text).data!,
              (children[0] as Icon).color != Colors.transparent,
            ),
      ];
    }

    expect(list(withDefault: true), [
      ('Default', true),
      ('Speakers', false),
      ('Headphones', false),
    ]);
    chosen = 'b';
    expect(list(withDefault: true), [
      ('Default', false),
      ('Speakers', false),
      ('Headphones', true),
    ]);
    chosen = 'unplugged';
    expect(list(withDefault: true), contains(('Default', true)));
    expect(list(withDefault: false), [('Speakers', true), ('Headphones', false)]);
    expect(list(withDefault: true, none: true), isEmpty);
  });

  MeetingLink meetingLink(int n) => MeetingLink(MeetingLink.live, '$n' * 40);

  test('understands the links that open the app', () {
    final id = 'a1' * 20;
    expect('${MeetingLink.parse('raza://m/$id')}', 'https://raza.huzaifakhan.com/m/$id');
    expect(
      MeetingLink.parse('raza://m/$id/'),
      MeetingLink.parse('https://raza.huzaifakhan.com/m/$id'),
    );
    for (final bad in [
      'raza://m/',
      'raza://x/$id',
      'raza://m/$id/../x',
      'raza:$id',
      'https://example.com/m/$id',
    ]) {
      expect(MeetingLink.parse(bad), isNull, reason: bad);
    }
  });

  test('keeps the pass of an invite out of the link', () {
    final pass = '0-${'b' * 20}';
    for (final link in ['raza://m/$id#$pass', 'https://raza.huzaifakhan.com/m/$id#$pass']) {
      final parsed = MeetingLink.parse(link)!;
      expect(parsed.pass, pass);
      expect('$parsed', 'https://raza.huzaifakhan.com/m/$id');
      expect(parsed, MeetingLink.parse('https://raza.huzaifakhan.com/m/$id'));
    }
    expect(MeetingLink.parse('raza://m/$id#other')!.pass, '');

    final settings = Settings.load();
    for (var i = 0; i < 40; i++) {
      settings.savePass('$i', pass);
    }
    settings.savePass('39', ''); // a link without one does not take it away
    expect(
      [settings.passFor('39'), settings.passFor('10'), settings.passFor('9')],
      [pass, pass, ''],
    );
  });

  testWidgets('shows who wants to join until someone answers', (tester) async {
    final answers = <(String, bool)>[], came = <String>[];
    final door = Door(
      answer: (id, {required ok}) async => answers.add((id, ok)),
      onNew: came.add,
      onError: fail,
    );
    void ask(Map<String, Object?> message) => door.receive(utf8.encode(jsonEncode(message)));
    await tester.pumpWidget(
      MaterialApp(
        theme: razaTheme,
        home: Scaffold(
          body: ListenableBuilder(
            listenable: door,
            builder: (context, _) => Column(
              children: [
                DoorKnock(door: door, onOpen: door.hideKnock),
                WaitingList(door),
              ],
            ),
          ),
        ),
      ),
    );
    door.receive([1, 2, 3]); // nonsense
    for (var i = 0; i < 6; i++) {
      ask({'id': 'a', 'name': 'Sara'}); // every two seconds
      await tester.pump();
      expect(find.textContaining('wants to join'), i < 5 ? findsOneWidget : findsNothing);
      expect(find.text('Decline'), findsOneWidget); // still waiting
      await tester.pump(const Duration(seconds: 2));
    }
    ask({'id': 'b', 'name': 'Omar'});
    await tester.pump();
    expect(came, ['Sara', 'Omar']);
    expect(door.knock?.name, 'Omar');
    await tester.tap(find.text('Let in').at(1)); // in the list, under Omar’s notice
    ask({'id': 'a', 'name': 'Sara'}); // was on its way
    await tester.pump();
    expect(answers, [('a', true)]);
    expect([for (final p in door.asking) p.name], ['Omar']);
    ask({'id': 'b', 'done': true}); // someone else answered
    expect(door.asking, isEmpty);
    ask({'id': 'c', 'name': 'Cem'});
    await tester.pump(const Duration(seconds: 9)); // gave up
    expect(find.text('Decline'), findsNothing);
    expect(door.knock, isNull);
    door.dispose();
  });

  testWidgets('can stop waiting before joining', (tester) async {
    tester.view.physicalSize = const Size(1600, 1200);
    addTearDown(tester.view.reset);
    final settings = Settings.load()..name = 'Sara';
    await tester.pumpWidget(
      MaterialApp(
        theme: razaTheme,
        home: PreJoin(
          settings: settings,
          onHome: () {},
          onJoin: (choices, waiting) async {
            waiting.asking.value = true;
            while (!waiting.cancelled) {
              await Future<void>.delayed(const Duration(milliseconds: 100));
            }
            throw const RazaException('');
          },
        ),
      ),
    );
    await tester.tap(find.text('Join meeting'));
    await tester.pump();
    expect(find.textContaining('Waiting for someone in the meeting'), findsOne);
    await tester.tap(find.text('Cancel'));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump();
    expect(find.text('Join meeting'), findsOne);
    expect(find.byType(ErrorText), findsNothing);
  });

  test('remembers the last meetings', () {
    final start = DateTime(2026, 12, 29, 14, 5);
    var list = <RecentMeeting>[];
    for (var i = 1; i <= 7; i++) {
      final at = start.add(Duration(hours: i));
      list = rememberMeeting(list, meetingLink(i), at: at, now: at, people: const []);
      if (i == 1) list = [list.single.copyWith(name: 'Standup', pinned: true)];
    }
    expect(
      [for (final m in list) m.link.meeting[0]].join(),
      '176543',
    ); // the pinned one and the last 5
    // Written and read again.
    final settings = Settings.load()..recentMeetings = list;
    expect(settings.recentMeetings.first.name, 'Standup');

    // A call that goes on keeps its name.
    list = rememberMeeting(
      list,
      meetingLink(1),
      at: start,
      now: start.add(const Duration(minutes: 65)),
      people: ['Ali', 'Sara'],
    );
    final standup = list.first;
    expect((standup.title, standup.pinned), ('Standup', true));
    expect(standup.details(start), 'Today 14:05 · 1 h 5 min · Ali, Sara');
    expect(standup.copyWith(name: '').title, 'With Ali, Sara');
    expect(
      standup.copyWith(name: '', lasted: Duration.zero).details(start.add(const Duration(days: 1))),
      'Yesterday 14:05 · under 1 min',
    );
    expect(standup.details(DateTime(2027)), startsWith('29 Dec 14:05'));

    expect(toRejoin([standup], standup.left.add(const Duration(minutes: 9))), standup);
    expect(toRejoin([standup], standup.left.add(const Duration(minutes: 10))), isNull);

    settings.recentMeetings = [standup];
    expect(RecentMeeting.read({'link': 'https://example.com'}), isNull);
    expect(RecentMeeting.read('broken'), isNull);
  });

  testWidgets('names, pins, opens and removes recent meetings', (tester) async {
    final now = DateTime.now();
    final settings = Settings.load();
    settings.recentMeetings = [
      for (var i = 1; i <= 3; i++)
        RecentMeeting(
          link: meetingLink(i),
          at: now.subtract(Duration(hours: i)),
          people: ['Person $i'],
        ),
    ];
    final opened = <MeetingLink>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: razaTheme,
        home: Material(
          child: RecentMeetings(settings: settings, onMeeting: opened.add),
        ),
      ),
    );
    await tester.tap(find.byTooltip('Name With Person 2'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), ' Daily standup ');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Pin Daily standup'));
    await tester.pumpAndSettle();
    expect(settings.recentMeetings.first.name, 'Daily standup');
    expect(find.byTooltip('Remove Daily standup'), findsNothing);

    await tester.tap(find.byTooltip('Name Daily standup'));
    await tester.pump();
    await tester.enterText(find.byType(TextField), 'Something else');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Daily standup'));
    expect(opened.single, meetingLink(2));

    await tester.tap(find.byTooltip('Remove With Person 1'));
    await tester.pumpAndSettle();
    expect(settings.recentMeetings, hasLength(2));
    await tester.tap(find.text('Clear all but pinned'));
    await tester.pumpAndSettle();
    expect(settings.recentMeetings.single.name, 'Daily standup');
  });

  testWidgets('draws the island and knows where its buttons are', (tester) async {
    final status = (
      time: '12:45',
      people: const <IslandPerson>[],
      presenter: 'Me',
      presenting: true,
      mic: false,
      camera: false,
      cursors: true,
      busy: false,
      reconnecting: false,
      unread: 1,
      waiting: 2,
      message: (name: 'Ali', colour: Colors.red, text: 'Hello ' * 40),
      messages: 1,
      problem: null,
    );
    final picture = Offscreen();
    await tester.runAsync(() async {
      final open = await picture.draw(IslandOpen(status: status, askToLeave: false), 1.5);
      expect(open['width'], 372 * 1.5);
      expect((open['pixels']! as Uint8List).length, 558 * (open['height']! as int) * 4);
      final buttons = open['buttons']! as List<Map<String, Object>>;
      expect(buttons.map((b) => b['id']), [
        'off', 'chat', 'mic', 'camera', 'stop', 'cursors', 'open', 'leave', //
      ]);
      expect(buttons.last['width'], 48 * 1.5);
      expect(buttons.last['x']! as double, greaterThan(400));

      final small = await picture.draw(IslandSmall(status: status), 1);
      expect(small['height'], 40);
      expect(small['buttons'], isEmpty);
      final alone = await picture.draw(IslandAlone(text: leavingText(5)), 1);
      expect((alone['buttons']! as List).length, 2);
      expect(alone['height']! as int, lessThan(200)); // not as high as it may be
      final door = await picture.draw(IslandDoor(name: 'Sara ' * 20), 1);
      expect([for (final b in door['buttons']! as List) (b as Map)['id']], ['decline', 'let-in']);
      final both = await picture.draw(
        IslandOpen(status: status, askToLeave: false, waiting: 'Sara ' * 20),
        1,
      );
      expect(both['width'], 372);
      expect((both['buttons']! as List).length, buttons.length + 2);
    });
    expect(tester.takeException(), isNull);
  });

  test('remembers the last 8 people who were invited', () {
    expect(rememberEmails(['new@x.com', 'A@x.com'], ['a@x.com', 'b@x.com']), [
      'new@x.com',
      'A@x.com',
      'b@x.com',
    ]);
    expect(rememberEmails(['new@x.com'], [for (var i = 0; i < 8; i++) '$i@x.com']), hasLength(8));
  });

  test('suggests people while typing', () {
    const recent = ['sara@x.com', 'omar@x.com'];
    expect(suggestEmails('', recent).emails, recent);
    final started = suggestEmails('ali@x.com, OM', recent);
    expect(started.emails, ['omar@x.com']);
    expect(started.pick('omar@x.com'), 'ali@x.com, omar@x.com');
    final whole = suggestEmails('ali@x.com, Sara@x.com', recent);
    expect(whole.emails, ['omar@x.com']);
    expect(whole.pick('omar@x.com'), 'ali@x.com, Sara@x.com, omar@x.com');
  });

  testWidgets('adds and removes recent people when inviting', (tester) async {
    final settings = Settings.load()..recentEmails = ['sara@x.com', 'omar@x.com'];
    await tester.pumpWidget(
      MaterialApp(
        theme: razaTheme,
        home: MediaQuery(
          // The font of the tests is much wider than Raza's.
          data: const MediaQueryData(size: Size(800, 600), textScaler: TextScaler.linear(0.5)),
          child: InviteDialog(
            link: MeetingLink.parse('https://raza.huzaifakhan.com/m/$id')!,
            name: 'Ali',
            settings: settings,
            onCopyLink: () async {},
          ),
        ),
      ),
    );
    await tester.tap(find.text('sara@x.com'));
    await tester.pump();
    expect(tester.widget<TextField>(find.byType(TextField)).controller!.text, 'sara@x.com');
    expect(find.byType(InputChip), findsOne);
    await tester.tap(find.byIcon(Icons.close));
    await tester.pumpAndSettle();
    expect(find.byType(InputChip), findsNothing);
    expect(settings.recentEmails, ['sara@x.com']);
  });

  test('allows a higher speed for VP8 in an answer', () {
    const start = 'm=video 9 UDP/TLS/RTP/SAVPF 96 98\r\na=rtpmap:96 VP8/90000\r\n';
    const end = 'a=rtpmap:98 VP9/90000\r\na=fmtp:98 profile-id=0\r\n';
    expect(
      withHighestSpeed('$start$end', 8000),
      '${start}a=fmtp:96 x-google-max-bitrate=8000\r\n$end',
    );
  });
}
