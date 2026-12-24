import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'theme.dart';

/// Must stay the same as in src/useChat.ts, because website and app users share a call.
const chatTopic = 'chat';
const _longest = 2000;
const _peekLasts = Duration(seconds: 6);
const _groupWithin = Duration(minutes: 1);

typedef ChatMessage = ({
  String from,
  String name,
  Color colour,
  bool mine,
  String text,
  DateTime time,
});

/// The text of a message from someone else, or null if there is none.
String? readChat(List<int> data) {
  final text = utf8.decode(data, allowMalformed: true).trim();
  if (text.isEmpty) return null;
  return text.length > _longest ? text.substring(0, _longest) : text;
}

/// Messages go straight to the people in the call. They are stored nowhere and end with the call.
class Chat extends ChangeNotifier {
  Chat({required this._send});

  final Future<void> Function(String text) _send;
  final List<ChatMessage> messages = [];

  /// Kept here, so that closing the panel does not lose it.
  final draft = TextEditingController();
  bool _open = false;
  int _seen = 0;
  Timer? _timer;
  ChatMessage? _peek;

  bool get open => _open;
  set open(bool open) {
    _open = open;
    _seen = messages.length;
    _peek = null;
    notifyListeners();
  }

  /// The newest message, for a few seconds, while the panel is closed.
  ChatMessage? get peek => _open ? null : _peek;
  int get unread => _open ? 0 : messages.skip(_seen).where((m) => !m.mine).length;

  Future<void> send(String text) => _send(text);

  void add({
    required String from,
    required String name,
    required Color colour,
    required bool mine,
    required String text,
  }) {
    final message = (
      from: from,
      name: name,
      colour: colour,
      mine: mine,
      text: text,
      time: DateTime.now(),
    );
    messages.add(message);
    if (!mine) {
      _peek = message;
      _timer?.cancel();
      _timer = Timer(_peekLasts, () {
        _peek = null;
        notifyListeners();
      });
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    draft.dispose();
    super.dispose();
  }
}

/// The newest message, shown over the call while the chat is closed.
class ChatPeek extends StatelessWidget {
  const ChatPeek({super.key, required this.chat});
  final Chat chat;

  @override
  Widget build(BuildContext context) {
    final message = chat.peek;
    if (message == null) return const SizedBox.shrink();
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 320),
      child: Material(
        color: Look.panel,
        elevation: 8,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: Look.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => chat.open = true,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '${message.name}  ',
                    style: TextStyle(
                      fontWeight: FontWeight.w700,
                      // A little lighter, so it is easy to read on the dark background.
                      color: Color.lerp(message.colour, Colors.white, 0.25),
                    ),
                  ),
                  TextSpan(text: message.text.replaceAll('\n', ' ')),
                ],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14.4),
            ),
          ),
        ),
      ),
    );
  }
}

class ChatPanel extends StatefulWidget {
  const ChatPanel({super.key, required this.chat});
  final Chat chat;

  @override
  State<ChatPanel> createState() => _ChatPanelState();
}

class _ChatPanelState extends State<ChatPanel> {
  final _scroll = ScrollController();
  late final _focus = FocusNode(onKeyEvent: _onKey);
  bool _busy = false;
  bool _failed = false;

  Chat get _chat => widget.chat;

  @override
  void dispose() {
    _scroll.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _onKey(FocusNode node, KeyEvent event) {
    final enter =
        event.logicalKey == LogicalKeyboardKey.enter ||
        event.logicalKey == LogicalKeyboardKey.numpadEnter;
    if (!enter || HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    if (_chat.draft.value.isComposingRangeValid) return KeyEventResult.ignored;
    if (event is KeyDownEvent) unawaited(_submit());
    return KeyEventResult.handled;
  }

  Future<void> _submit() async {
    final text = _chat.draft.text.trim();
    if (text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await _chat.send(text);
      _chat.draft.clear();
    } on Exception {
      _failed = true;
    }
    if (!mounted) return;
    setState(() => _busy = false);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) => Container(
    width: 320,
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Look.panel,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: const Color(0x1affffff)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 12,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text('Chat', style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700)),
            ),
            RoundButton(
              icon: Icons.close,
              label: 'Close chat',
              width: 40,
              height: 40,
              style: RoundStyle.clear,
              onPressed: () => _chat.open = false,
            ),
          ],
        ),
        Expanded(
          child: SelectionArea(
            // The newest is at the bottom, and stays there unless you scrolled up to read.
            child: ListView.builder(
              controller: _scroll,
              reverse: true,
              itemCount: _chat.messages.length + 1,
              itemBuilder: (context, i) {
                final at = _chat.messages.length - 1 - i;
                if (at < 0) {
                  return const Text(
                    'Only people in the call now can see new messages. The chat is gone when you '
                    'leave.',
                    style: smallMuted,
                  );
                }
                final message = _chat.messages[at];
                final before = at > 0 ? _chat.messages[at - 1] : null;
                return _Bubble(
                  key: ValueKey(at),
                  message: message,
                  first:
                      before?.from != message.from ||
                      message.time.difference(before!.time) >= _groupWithin,
                );
              },
            ),
          ),
        ),
        if (_failed) const ErrorText('Not sent. Check your connection and try again.'),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 8,
          children: [
            Expanded(
              child: TextField(
                controller: _chat.draft,
                focusNode: _focus,
                autofocus: true,
                minLines: 1,
                maxLines: 5,
                maxLength: _longest,
                style: const TextStyle(fontSize: 15),
                decoration: InputDecoration(
                  hintText: 'Send a message',
                  counterText: '',
                  isDense: true,
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(color: Color(0x30ffffff)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(24),
                    borderSide: const BorderSide(color: Look.accentLight),
                  ),
                ),
              ),
            ),
            ValueListenableBuilder(
              valueListenable: _chat.draft,
              builder: (context, draft, _) => RoundButton(
                icon: Icons.send_rounded,
                label: 'Send message',
                width: 48,
                style: RoundStyle.active,
                onPressed: _busy || draft.text.trim().isEmpty ? null : _submit,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

/// Other people's messages are on the left, your own on the right.
class _Bubble extends StatelessWidget {
  const _Bubble({super.key, required this.message, required this.first});
  final ChatMessage message;

  /// Starts a group of messages from one person.
  final bool first;

  @override
  Widget build(BuildContext context) {
    final mine = message.mine;
    const round = Radius.circular(16);
    const corner = Radius.circular(3);
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: EdgeInsets.only(top: first ? 13 : 5, right: 6),
        padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
        constraints: const BoxConstraints(maxWidth: 250),
        decoration: BoxDecoration(
          color: mine ? const Color(0xff6a3117) : const Color(0x17ffffff),
          borderRadius: BorderRadius.only(
            topLeft: first && !mine ? corner : round,
            topRight: first && mine ? corner : round,
            bottomLeft: round,
            bottomRight: round,
          ),
        ),
        child: IntrinsicWidth(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                spacing: 6,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (first && !mine)
                          Padding(
                            padding: const EdgeInsets.only(top: 2, bottom: 3),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              spacing: 6,
                              children: [
                                CircleAvatar(radius: 5, backgroundColor: message.colour),
                                Flexible(
                                  child: Text(
                                    message.name,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontSize: 12.8,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        _MessageText(message.text),
                      ],
                    ),
                  ),
                  _CopyButton(message.text),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 6, top: 1),
                child: Text(
                  MaterialLocalizations.of(context)
                      .formatTimeOfDay(TimeOfDay.fromDateTime(message.time)),
                  textAlign: TextAlign.right,
                  style: const TextStyle(fontSize: 11.2, color: Color(0xb0ffffff)),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

final _link = RegExp('https?://[^\\s<>"]*[^\\s<>".,;:!?)\\]\']', caseSensitive: false);

/// A message with links that open in the browser.
class _MessageText extends StatefulWidget {
  const _MessageText(this.text);
  final String text;

  @override
  State<_MessageText> createState() => _MessageTextState();
}

class _MessageTextState extends State<_MessageText> {
  final List<TapGestureRecognizer> _taps = [];
  late final List<InlineSpan> _parts = _split();

  List<InlineSpan> _split() {
    final parts = <InlineSpan>[];
    widget.text.splitMapJoin(
      _link,
      onMatch: (match) {
        final address = match[0]!;
        final tap = TapGestureRecognizer()
          ..onTap = () {
            final uri = Uri.tryParse(address);
            if (uri != null) unawaited(launchUrl(uri));
          };
        _taps.add(tap);
        parts.add(
          TextSpan(
            text: address,
            recognizer: tap,
            mouseCursor: SystemMouseCursors.click,
            style: const TextStyle(
              color: Look.accentLight,
              decoration: TextDecoration.underline,
              decorationColor: Look.accentLight,
            ),
          ),
        );
        return '';
      },
      onNonMatch: (text) {
        if (text.isNotEmpty) parts.add(TextSpan(text: text));
        return '';
      },
    );
    return parts;
  }

  @override
  void dispose() {
    for (final tap in _taps) {
      tap.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) =>
      Text.rich(TextSpan(children: _parts), style: const TextStyle(fontSize: 15.2, height: 1.4));
}

class _CopyButton extends StatefulWidget {
  const _CopyButton(this.text);
  final String text;

  @override
  State<_CopyButton> createState() => _CopyButtonState();
}

class _CopyButtonState extends State<_CopyButton> {
  bool _copied = false;

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: widget.text));
    if (!mounted) return;
    setState(() => _copied = true);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _copied = false);
  }

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: _copied ? 'Copied' : 'Copy message',
    onPressed: _copy,
    icon: Icon(_copied ? Icons.check : Icons.copy_outlined, size: 16),
    padding: EdgeInsets.zero,
    style: IconButton.styleFrom(
      fixedSize: const Size.square(28),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: _copied ? const Color(0xff4cd787) : const Color(0xb0ffffff),
    ),
  );
}
