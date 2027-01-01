import 'dart:async';
import 'dart:convert';

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'chat_files.dart';
import 'file_dialogs.dart';
import 'theme.dart';
import 'window.dart';

/// Must stay the same as in src/useChat.ts, because website and app users share a call.
const chatTopic = 'chat';
const _peekLasts = Duration(seconds: 6);
const _groupWithin = Duration(minutes: 1);

typedef ChatMessage = ({
  String from,
  String name,
  Color colour,
  bool mine,
  String text, // empty for a file
  DateTime time,
  ChatFile? file,
  bool earlier, // from before this person joined
});

/// One line, where there is no room for a picture.
String summaryOf(ChatMessage message) => switch (message.file) {
  null => message.text.replaceAll('\n', ' '),
  final file when file.isPicture => 'sent a picture',
  final file => 'sent ${file.name}',
};

/// The text of a message from someone else, or null if there is none.
String? readChat(List<int> data) {
  final text = utf8.decode(data, allowMalformed: true).trim();
  if (text.isEmpty) return null;
  return text.length > maxMessage ? text.substring(0, maxMessage) : text;
}

/// Messages and files go straight to the people in the call. No server stores them: people who join
/// later get them from the others, and they are gone when everyone has left.
class Chat extends ChangeNotifier {
  Chat({required this._send, required this._sendFile, required this.fetch, this.log});

  final void Function(Map<String, Object?> event)? log;

  final Future<void> Function(String text) _send;
  final void Function(ChatFile file) _sendFile;

  /// Gets the file of a message that is not here yet, or sends an own one again.
  final void Function(ChatMessage message) fetch;
  final List<ChatMessage> messages = [];

  /// Kept here, so that closing the panel does not lose it.
  final draft = TextEditingController();

  /// Chosen, but not sent yet.
  final List<ChatFile> files = [];
  String problem = '';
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

  /// Tells that one of the files changed.
  void changed() => notifyListeners();

  void choose(List<PickedFile> picked) {
    final problems = <String>[];
    for (final (:name, :bytes, :size) in picked) {
      if (size > maxFile) {
        problems.add('$name is too large. Files can have 10 MB at most.');
      } else if (size == 0) {
        problems.add('$name is empty, or a folder.');
      } else if (bytes != null) {
        files.add(
          ChatFile(id: newFileId(), name: name, type: typeOf(name), size: size, bytes: bytes),
        );
      }
    }
    problem = problems.join(' ');
    notifyListeners();
  }

  void unchoose(ChatFile file) {
    files.remove(file);
    problem = '';
    notifyListeners();
  }

  void sendChosen() {
    final chosen = [...files];
    files.clear();
    problem = '';
    chosen.forEach(_sendFile);
    notifyListeners();
  }

  ChatFile? fileWith(String id) =>
      messages.map((m) => m.file).nonNulls.where((f) => f.id == id).firstOrNull;

  /// For people who join later.
  List<EarlierMessage> history() {
    final now = DateTime.now();
    return [
      for (final m in messages)
        if (m.file?.state != FileState.failed)
          (
            from: m.from,
            name: m.name,
            colour: '#${(m.colour.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0')}',
            text: m.text,
            ago: now.difference(m.time),
            file: m.file,
          ),
    ];
  }

  /// Puts what others wrote before this person [joined] above the rest. Returns what was new.
  List<ChatMessage> addEarlier(
    List<EarlierMessage> given, {
    required DateTime joined,
    required String me,
  }) {
    final now = DateTime.now();
    final here = [...messages];
    final earlier = <ChatMessage>[];
    for (final m in given) {
      final time = now.subtract(m.ago);
      // Those sent while this person was joining may have arrived here as well.
      if (time.isAfter(joined.subtract(const Duration(seconds: 5)))) {
        final same = here.indexWhere(
          (h) => m.file == null ? h.from == m.from && h.text == m.text : h.file?.id == m.file!.id,
        );
        if (same >= 0) {
          here.removeAt(same);
          continue;
        }
      }
      earlier.add((
        from: m.from,
        name: m.name,
        colour: teamColour(m.colour),
        mine: m.from == me,
        text: m.text,
        time: time,
        file: m.file,
        earlier: true,
      ));
    }
    messages.insertAll(0, earlier);
    if (_open || _seen > 0) _seen += earlier.length;
    notifyListeners();
    return earlier;
  }

  void add({
    required String from,
    required String name,
    required Color colour,
    required bool mine,
    required String text,
    ChatFile? file,
  }) {
    final message = (
      from: from,
      name: name,
      colour: colour,
      mine: mine,
      text: text,
      time: DateTime.now(),
      file: file,
      earlier: false,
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
                  TextSpan(text: summaryOf(message)),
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
    final control = HardwareKeyboard.instance.isControlPressed;
    if (control && event is KeyDownEvent && event.logicalKey == LogicalKeyboardKey.keyV) {
      unawaited(_paste());
    }
    if (!enter || HardwareKeyboard.instance.isShiftPressed) return KeyEventResult.ignored;
    if (_chat.draft.value.isComposingRangeValid) return KeyEventResult.ignored;
    if (event is KeyDownEvent) unawaited(_submit());
    return KeyEventResult.handled;
  }

  /// Pictures and files. The text field takes text by itself.
  Future<void> _paste() async {
    try {
      final found = await AppWindow.clipboardFiles(log: _chat.log);
      if (found.isNotEmpty && mounted) _chat.choose(found);
    } catch (error) {
      _chat.log?.call({'event': 'clipboard', 'error': '$error'});
    }
  }

  Future<void> _pick() async {
    final picked = await pickFiles();
    if (!mounted) return;
    if (picked.isNotEmpty) _chat.choose(picked);
    _focus.requestFocus();
  }

  Future<void> _submit() async {
    final text = _chat.draft.text.trim();
    if (_busy || text.isEmpty && _chat.files.isEmpty) return;
    if (text.isEmpty) return _chat.sendChosen();
    setState(() {
      _busy = true;
      _failed = false;
    });
    try {
      await _chat.send(text);
      _chat.draft.clear();
      _chat.sendChosen();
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
                    'People who join later can read this chat too. Nothing is stored: it is gone when '
                    'everyone has left.',
                    style: smallMuted,
                  );
                }
                final message = _chat.messages[at];
                final before = at > 0 ? _chat.messages[at - 1] : null;
                return _Bubble(
                  key: ValueKey((message.time, at)),
                  message: message,
                  onFetch: () => _chat.fetch(message),
                  first:
                      before?.from != message.from ||
                      message.time.difference(before!.time) >= _groupWithin,
                );
              },
            ),
          ),
        ),
        if (_failed) const ErrorText('Not sent. Check your connection and try again.'),
        if (_chat.problem.isNotEmpty) ErrorText(_chat.problem),
        if (_chat.files.isNotEmpty)
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 150),
            child: SingleChildScrollView(
              child: Column(
                spacing: 6,
                children: [
                  for (final file in _chat.files)
                    _Chosen(file: file, onRemove: () => _chat.unchoose(file)),
                ],
              ),
            ),
          ),
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          spacing: 8,
          children: [
            RoundButton(
              icon: Icons.attach_file,
              label: 'Add pictures or files',
              width: 48,
              onPressed: _pick,
            ),
            Expanded(
              child: TextField(
                controller: _chat.draft,
                focusNode: _focus,
                autofocus: true,
                minLines: 1,
                maxLines: 5,
                maxLength: maxMessage,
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
                onPressed: _busy || draft.text.trim().isEmpty && _chat.files.isEmpty
                    ? null
                    : _submit,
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
  const _Bubble({super.key, required this.message, required this.first, required this.onFetch});
  final ChatMessage message;
  final VoidCallback onFetch;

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
                        if (message.file case final file?)
                          _FileView(file: file, mine: mine)
                        else
                          _MessageText(message.text),
                      ],
                    ),
                  ),
                  if (message.file case final file?)
                    _FileButton(file: file, onFetch: onFetch)
                  else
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
  Widget build(BuildContext context) => _SmallButton(
    icon: _copied ? Icons.check : Icons.copy_outlined,
    label: _copied ? 'Copied' : 'Copy message',
    colour: _copied ? const Color(0xff4cd787) : const Color(0xb0ffffff),
    onPressed: _copy,
  );
}

class _SmallButton extends StatelessWidget {
  const _SmallButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.colour = const Color(0xb0ffffff),
  });
  final IconData icon;
  final String label;
  final Color colour;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: label,
    onPressed: onPressed,
    icon: Icon(icon, size: 16),
    padding: EdgeInsets.zero,
    style: IconButton.styleFrom(
      fixedSize: const Size.square(28),
      minimumSize: Size.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      foregroundColor: colour,
    ),
  );
}

/// Saves the file, or gets it if it is not here.
class _FileButton extends StatelessWidget {
  const _FileButton({required this.file, required this.onFetch});
  final ChatFile file;
  final VoidCallback onFetch;

  @override
  Widget build(BuildContext context) => switch (file.state) {
    FileState.moving => const SizedBox(width: 6),
    FileState.ready => _SaveButton(file),
    FileState.offered => _SmallButton(
      icon: Icons.download_outlined,
      label: 'Download',
      onPressed: onFetch,
    ),
    FileState.failed => _SmallButton(icon: Icons.refresh, label: 'Try again', onPressed: onFetch),
  };
}

class _SaveButton extends StatefulWidget {
  const _SaveButton(this.file);
  final ChatFile file;

  @override
  State<_SaveButton> createState() => _SaveButtonState();
}

class _SaveButtonState extends State<_SaveButton> {
  bool? _saved;

  Future<void> _save() async {
    final saved = await saveFile(widget.file);
    if (!mounted || saved == null) return;
    setState(() => _saved = saved);
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _saved = null);
  }

  @override
  Widget build(BuildContext context) {
    final (icon, label, colour) = switch (_saved) {
      null => (Icons.download_outlined, 'Save', const Color(0xb0ffffff)),
      true => (Icons.check, 'Saved', const Color(0xff4cd787)),
      false => (Icons.error_outline, 'Could not save', const Color(0xffff8a8a)),
    };
    return _SmallButton(icon: icon, label: label, colour: colour, onPressed: _save);
  }
}

class _FileView extends StatelessWidget {
  const _FileView({required this.file, required this.mine});
  final ChatFile file;
  final bool mine;

  String get _status => switch (file.state) {
    FileState.moving => '${mine ? 'Sending' : 'Receiving'}… ${(file.progress * 100).round()}%',
    FileState.failed => mine ? 'Not sent' : 'Could not get it',
    _ => sizeText(file.size),
  };

  void _showLarge(BuildContext context) => unawaited(
    showDialog<void>(
      context: context,
      barrierColor: const Color(0xe60d0c13),
      builder: (context) => GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => Navigator.pop(context),
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Image.memory(file.bytes!, semanticLabel: file.name),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final bytes = file.bytes;
    if (bytes == null || !file.isPicture) return _row();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Tooltip(
          message: 'Show larger',
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: GestureDetector(
              onTap: () => _showLarge(context),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 220),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(10),
                  child: Image.memory(
                    bytes,
                    semanticLabel: file.name,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => _row(),
                  ),
                ),
              ),
            ),
          ),
        ),
        if (file.state != FileState.ready) Text(_status, style: _small),
      ],
    );
  }

  static const _small = TextStyle(
    fontSize: 12,
    color: Color(0xb0ffffff),
    fontFeatures: [FontFeature.tabularFigures()],
  );

  Widget _row() => Column(
    children: [
      _FileLine(
        name: file.name,
        below: Text(_status, style: _small),
      ),
      if (file.state == FileState.moving)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: LinearProgressIndicator(
            value: file.progress,
            minHeight: 3,
            borderRadius: BorderRadius.circular(3),
            color: Look.accentLight,
            backgroundColor: const Color(0x20ffffff),
          ),
        ),
    ],
  );
}

class _FileLine extends StatelessWidget {
  const _FileLine({required this.name, required this.below, this.picture});
  final String name;
  final Widget below;
  final Widget? picture;

  @override
  Widget build(BuildContext context) => Row(
    spacing: 10,
    children: [
      picture ?? const Icon(Icons.insert_drive_file_outlined, size: 20),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              name,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 14.4),
            ),
            below,
          ],
        ),
      ),
    ],
  );
}

/// A file that will go with the next message.
class _Chosen extends StatelessWidget {
  const _Chosen({required this.file, required this.onRemove});
  final ChatFile file;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.fromLTRB(8, 5, 5, 5),
    decoration: BoxDecoration(
      color: const Color(0x12ffffff),
      borderRadius: BorderRadius.circular(12),
    ),
    child: Row(
      children: [
        Expanded(
          child: _FileLine(
            name: file.name,
            below: Text(sizeText(file.size), style: _FileView._small),
            picture: !file.isPicture
                ? null
                : ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: Image.memory(
                      file.bytes!,
                      width: 40,
                      height: 40,
                      cacheWidth: 120,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => const Icon(Icons.broken_image_outlined),
                    ),
                  ),
          ),
        ),
        _SmallButton(icon: Icons.close, label: 'Remove ${file.name}', onPressed: onRemove),
      ],
    ),
  );
}
