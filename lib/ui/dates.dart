import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

/// Changes dates that are already set. Everyone sees what would move first,
/// and only the project's lead or an admin can approve it.
class ChangeDatesPage extends StatefulWidget {
  const ChangeDatesPage(this.task, {super.key});
  final Task task;

  @override
  State<ChangeDatesPage> createState() => _ChangeDatesPageState();
}

class _ChangeDatesPageState extends State<ChangeDatesPage> {
  late DateTime? _start = widget.task.start;
  late int? _days = widget.task.durationDays;
  DatePreview? _preview;

  Future<void> _show(PmsStore store) async {
    DatePreview? found;
    final ok = await attempt(
      context,
      () async =>
          found = await store.previewDates(widget.task, _start!, _days!),
    );
    if (ok && mounted) setState(() => _preview = found);
  }

  Future<void> _approve(PmsStore store) async {
    final saved = await attempt(context, () => store.applyDates(_preview!));
    if (!mounted) return;
    if (!saved) return setState(() => _preview = null);
    showNote(context, 'New dates approved');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final start = widget.task.start;
    final preview = _preview;
    String day(DateTime? d) => d == null ? 'no date' : formatDay(d);
    return PageFrame(
      title: 'Change dates',
      bottom: preview == null
          ? GlassButton(
              'See what moves',
              onPressed: store.busy || _start == null || _days == null
                  ? null
                  : () => _show(store),
            )
          : preview.canApply && preview.moves.isNotEmpty
          ? GlassButton(
              'Approve new dates',
              onPressed: store.busy ? null : () => _approve(store),
            )
          : null,
      children: [
        Text(
          '${widget.task.code} · ${widget.task.title}',
          style: AppText.strong,
        ),
        Field(
          'Start date',
          DayField(
            start != null && start.isBefore(store.today) ? start : store.today,
            value: start,
            onChanged: (v) => setState(() {
              _start = v;
              _preview = null;
            }),
          ),
        ),
        Field(
          'Working days',
          DaysPicker(
            value: widget.task.durationDays,
            onChanged: (v) => setState(() {
              _days = v;
              _preview = null;
            }),
          ),
        ),
        if (preview != null)
          AppCard(
            title: 'What moves',
            children: [
              if (preview.moves.isEmpty)
                const EmptyNote('No due dates would change.'),
              for (final m in preview.moves)
                CardRow(
                  m.title,
                  '${m.code} · due ${day(m.before)}, moves to ${day(m.after)}',
                ),
              if (preview.moves.isNotEmpty && !preview.canApply)
                const Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    'Nothing has changed yet. Only the project lead or an admin '
                    'can approve new dates, so please ask them to change these.',
                    style: AppText.small,
                  ),
                ),
            ],
          ),
      ],
    );
  }
}
