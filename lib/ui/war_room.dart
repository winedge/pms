import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

import '../api/client.dart';
import '../data/models.dart';
import '../data/store.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Every room this person is in, the latest message first.
class WarRoomsPage extends StatelessWidget {
  const WarRoomsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return PageFrame(
      title: 'War Rooms',
      autoRefresh: store.refreshRooms,
      children: [
        if (store.rooms.isEmpty)
          const EmptyNote(
            'No rooms yet. A project gets its room once it is active.',
          ),
        for (final r in store.rooms)
          AppCard(
            key: ValueKey(r.id),
            title: r.name,
            trailing: r.unread == 0
                ? null
                : Pill(
                    r.mentioned ? '${r.unread} new · @you' : '${r.unread} new',
                    tone: r.mentioned ? AppColors.amber : AppColors.emerald,
                  ),
            onTap: () => open(context, RoomPage(r.id)),
            children: [
              if (r.last case final last?) ...[
                Text(
                  last.text == null
                      ? 'Open the room to read it'
                      : '${last.author}: ${last.text}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(formatDateTime(last.at), style: AppText.small),
              ] else
                const Text('No messages yet.', style: AppText.small),
            ],
          ),
      ],
    );
  }
}

/// One room on a page of its own.
class RoomPage extends StatelessWidget {
  const RoomPage(this.id, {super.key});
  final String id;

  @override
  Widget build(BuildContext context) => PageFrame(
    title: 'War Room · ${AppScope.of(context).projectName(id)}',
    body: RoomView(id),
  );
}

/// The messages of a room and the box to write in. It asks for newer messages
/// every five seconds.
class RoomView extends StatefulWidget {
  const RoomView(this.id, {super.key});
  final String id;

  @override
  State<RoomView> createState() => _RoomViewState();
}

class _RoomViewState extends State<RoomView> {
  late final PmsStore _store = AppScope.read(context);
  late final _text = TextEditingController(text: _store.drafts[widget.id]);
  final _scroll = ScrollController();
  Room? _room;

  /// Sorted by number. [_held] arrived while the reader was further up, and
  /// waits so that the page doesn't move under them.
  List<RoomMessage> _shown = [], _held = [];
  final _mentioned = <Person>{};
  bool _older = false, _loadingOlder = false, _sending = false;
  String? _problem;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    _refresh();
  }

  @override
  void dispose() {
    _store.drafts[widget.id] = _text.text;
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  bool get _atBottom => !_scroll.hasClients || _scroll.offset < 80;

  int get _last => (_held.lastOrNull ?? _shown.lastOrNull)?.number ?? 0;

  /// Runs a request that may fail without losing what is on screen.
  Future<void> _try(Future<void> Function() load) async {
    try {
      await load();
      if (mounted && _problem != null) setState(() => _problem = null);
    } on ApiException catch (e) {
      if (mounted) setState(() => _problem = e.message);
    }
  }

  Future<void> _refresh() => _try(() async {
    if (_room == null) {
      final room = await _store.loadRoom(widget.id);
      final (messages, older) = await _store.roomMessages(widget.id);
      if (!mounted) return;
      setState(() {
        _room = room;
        _shown = messages;
        _older = older;
      });
    } else {
      await _loadNewer();
    }
    await _markRead();
  });

  Future<void> _loadNewer() async {
    var more = true;
    while (more && mounted) {
      final List<RoomMessage> found;
      (found, more) = await _store.roomMessages(widget.id, after: _last);
      if (!mounted || found.isEmpty) return;
      // Two loads can overlap, so only what is really newer is added.
      final fresh = found.where((m) => m.number > _last).toList();
      setState(
        () => _atBottom && _held.isEmpty
            ? _shown = [..._shown, ...fresh]
            : _held = [..._held, ...fresh],
      );
    }
  }

  Future<void> _markRead() async {
    final last = _shown.lastOrNull?.number ?? 0;
    if (last <= _room!.lastRead) return;
    await _store.markRoomRead(widget.id, last);
    _room!.lastRead = last;
  }

  void _onScroll() {
    if (_atBottom && _held.isNotEmpty) _showHeld();
    if (_older &&
        !_loadingOlder &&
        _scroll.position.extentAfter < 400 &&
        _shown.isNotEmpty) {
      _loadOlder();
    }
  }

  void _showHeld() {
    setState(() {
      _shown = [..._shown, ..._held];
      _held = [];
    });
    _try(_markRead);
  }

  Future<void> _loadOlder() async {
    _loadingOlder = true;
    await _try(() async {
      final (found, more) = await _store.roomMessages(
        widget.id,
        before: _shown.first.number,
      );
      if (!mounted) return;
      setState(() {
        _shown = [...found, ..._shown];
        _older = more;
      });
    });
    _loadingOlder = false;
  }

  Future<void> _send() async {
    final text = _text.text.trim();
    setState(() => _sending = true);
    final sent = await attempt(context, () async {
      try {
        await _store.sendToRoom(widget.id, text, [
          for (final p in _mentioned)
            if (text.contains('@${p.name}')) p.id,
        ]);
      } on ApiException catch (e) {
        // The room closed, or someone mentioned has left it.
        if (e.code == 'RECORD_CLOSED' || e.code == 'VALIDATION_FAILED') {
          await _try(() async {
            _room = await _store.loadRoom(widget.id);
            _mentioned.removeWhere(
              (p) => !_room!.people.any((o) => o.id == p.id),
            );
          });
        }
        rethrow;
      }
    });
    if (!mounted) return;
    setState(() {
      _sending = false;
      if (!sent) return;
      _text.clear();
      _mentioned.clear();
    });
    if (!sent) return;
    if (_scroll.hasClients) _scroll.jumpTo(0);
    if (_held.isNotEmpty) _showHeld();
    await _refresh();
  }

  /// The "@" being typed and what follows it, up to the cursor.
  Match? get _asking {
    final at = _text.selection.baseOffset;
    if (at < 0) return null;
    return RegExp(r'(?:^|\s)@([^@\n]{0,40})$')
        .firstMatch(_text.text.substring(0, at));
  }

  List<Person> get _suggestions {
    final typed = _asking?.group(1)?.toLowerCase();
    if (typed == null) return const [];
    return [
      for (final p in _room!.people)
        if (p.name.toLowerCase().contains(typed)) p,
    ].take(5).toList();
  }

  void _mention(Person p) {
    final cursor = _text.selection.baseOffset;
    final start = cursor - _asking!.group(1)!.length;
    final name = '${p.name} ';
    _text.value = TextEditingValue(
      text: _text.text.replaceRange(start, cursor, name),
      selection: TextSelection.collapsed(offset: start + name.length),
    );
    setState(() => _mentioned.add(p));
  }

  @override
  Widget build(BuildContext context) {
    final room = _room;
    if (room == null) {
      return _problem == null
          ? const Center(
              child: CircularProgressIndicator(semanticsLabel: 'Loading'),
            )
          : Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  EmptyNote(_problem!),
                  TextButton(
                    onPressed: _refresh,
                    child: const Text('Try again'),
                  ),
                ],
              ),
            );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AutoRefresh(_refresh),
        Expanded(
          child: _shown.isEmpty
              ? const Center(child: EmptyNote('No messages yet.'))
              : ListView.builder(
                  controller: _scroll,
                  reverse: true,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: _shown.length,
                  itemBuilder: (_, i) {
                    final m = _shown[_shown.length - 1 - i];
                    return _Bubble(
                      m,
                      mine: m.author.id == _store.me.id,
                      key: ValueKey(m.number),
                    );
                  },
                ),
        ),
        if (_held.isNotEmpty)
          Center(
            child: TextButton.icon(
              onPressed: () {
                _scroll.jumpTo(0);
                if (_held.isNotEmpty) _showHeld();
              },
              icon: const Icon(Icons.arrow_downward, size: 18),
              label: Text('${_held.length} new'),
            ),
          ),
        if (_problem case final problem?)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(problem, style: AppText.small),
            ),
          ),
        if (room.allows('post'))
          ..._writer()
        else ...[
          const EmptyNote('This room is closed. You can still read it.'),
          // What was being written when it closed can still be copied.
          if (_text.text.isNotEmpty) SelectableText(_text.text),
        ],
      ],
    );
  }

  List<Widget> _writer() => [
    if (_suggestions.isNotEmpty)
      Wrap(
        spacing: 8,
        children: [
          for (final p in _suggestions)
            ActionChip(label: Text(p.name), onPressed: () => _mention(p)),
        ],
      ),
    Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      spacing: 8,
      children: [
        Expanded(
          child: TextField(
            controller: _text,
            readOnly: _sending,
            minLines: 1,
            maxLines: 5,
            maxLength: 5000,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              hintText: 'Message, @ to mention',
            ),
            // Only near the limit.
            buildCounter:
                (_, {required currentLength, required isFocused, maxLength}) =>
                    currentLength < 4500
                    ? null
                    : Text('$currentLength of $maxLength'),
            onChanged: (_) => setState(() {}),
          ),
        ),
        IconButton.filled(
          tooltip: 'Send',
          constraints: const BoxConstraints.tightFor(width: 48, height: 48),
          onPressed: _sending || _text.text.trim().isEmpty ? null : _send,
          icon: const Icon(Icons.send, size: 20),
        ),
      ],
    ),
  ];
}

class _Bubble extends StatefulWidget {
  const _Bubble(this.message, {super.key, required this.mine});
  final RoomMessage message;
  final bool mine;

  @override
  State<_Bubble> createState() => _BubbleState();
}

class _BubbleState extends State<_Bubble> {
  /// One for each code that opens a record.
  late final _taps = {
    for (final l in widget.message.links)
      l.code: TapGestureRecognizer()
        ..onTap = () => open(context, recordPage(l.type, l.id)),
  };

  @override
  void dispose() {
    for (final t in _taps.values) {
      t.dispose();
    }
    super.dispose();
  }

  List<InlineSpan> _spans() {
    final m = widget.message;
    final names = [for (final p in m.mentions) '@${p.name}']
      ..sort((a, b) => b.length - a.length);
    final parts = [
      ...names.map(RegExp.escape),
      for (final code in _taps.keys)
        '(?<![\\w-])${RegExp.escape(code)}(?![\\w-])',
    ];
    if (parts.isEmpty) return [TextSpan(text: m.text)];
    final spans = <InlineSpan>[];
    m.text.splitMapJoin(
      RegExp(parts.join('|')),
      onMatch: (found) {
        final text = found[0]!;
        final tap = _taps[text];
        spans.add(
          TextSpan(
            text: text,
            recognizer: tap,
            style: TextStyle(
              fontWeight: FontWeight.w600,
              color: AppColors.emerald,
              decoration: tap == null ? null : TextDecoration.underline,
            ),
          ),
        );
        return '';
      },
      onNonMatch: (text) {
        spans.add(TextSpan(text: text));
        return '';
      },
    );
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final m = widget.message;
    return Align(
      alignment: widget.mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        constraints: BoxConstraints(
          maxWidth: MediaQuery.sizeOf(context).width.clamp(0, 640) * .8,
        ),
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: widget.mine
              ? const Color(0xFFD3F5E6)
              : const Color(0xEBFFFFFF),
          border: Border.all(color: AppColors.line),
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (!widget.mine) Text(m.author.name, style: AppText.strong),
            Text.rich(TextSpan(children: _spans())),
            const SizedBox(height: 2),
            Text(formatDateTime(m.at), style: AppText.small),
          ],
        ),
      ),
    );
  }
}
