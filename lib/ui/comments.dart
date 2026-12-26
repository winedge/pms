import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Comments on one record.
class CommentsCard extends StatefulWidget {
  const CommentsCard(
    this.type,
    this.recordId, {
    super.key,
    required this.canAdd,
  });
  final RecordType type;
  final String recordId;
  final bool canAdd;

  @override
  State<CommentsCard> createState() => _CommentsCardState();
}

class _CommentsCardState extends State<CommentsCard> {
  final _text = TextEditingController();
  bool _internal = true;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _add(PmsStore store) async {
    final saved = await attempt(
      context,
      () => store.addComment(
        widget.type,
        widget.recordId,
        _text.text.trim(),
        internal: _internal,
      ),
    );
    if (saved && mounted) setState(_text.clear);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final comments = store.commentsOn(widget.recordId);
    return AppCard(
      title: 'Comments',
      children: [
        if (comments.isEmpty) const EmptyNote('No comments yet.'),
        for (final c in comments)
          CardRow(
            c.text,
            '${store.nameOf(c.authorId)} · ${formatDateTime(c.at)}',
            pill: Pill(c.internal ? 'Internal' : 'Client can see'),
          ),
        if (widget.canAdd) ...[
          Field(
            'Add a comment',
            TextField(
              controller: _text,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
              onChanged: (_) => setState(() {}),
            ),
          ),
          SwitchListTile(
            value: _internal,
            onChanged: (v) => setState(() => _internal = v),
            title: const Text('Internal only'),
            subtitle: const Text('Turn off to let the client see it'),
            contentPadding: EdgeInsets.zero,
          ),
          GlassButton(
            'Add comment',
            onPressed: _text.text.trim().isEmpty || store.busy
                ? null
                : () => _add(store),
          ),
        ],
      ],
    );
  }
}
