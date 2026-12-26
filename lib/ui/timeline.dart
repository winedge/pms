import 'package:flutter/material.dart';

import 'clients.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';
import 'work.dart';

class TimelinePage extends StatefulWidget {
  const TimelinePage({super.key});

  @override
  State<TimelinePage> createState() => _TimelinePageState();
}

class _TimelinePageState extends State<TimelinePage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final t = store.today;
    final monday = DateTime(t.year, t.month, t.day - t.weekday + 1);
    DateTime week(int n) =>
        DateTime(monday.year, monday.month, monday.day + 7 * n);
    final (from, to) = switch (_tab) {
      0 => (week(0), week(1)),
      1 => (week(1), week(2)),
      _ => (DateTime(t.year, t.month), DateTime(t.year, t.month + 1)),
    };
    final entries = <(DateTime, String, String, Widget?, Widget)>[
      for (final task in store.tasks)
        if (store.dueOf(task) case final due?)
          (
            due,
            task.title,
            '${task.code} · ${store.ownersOf(task)}',
            store.isOverdue(task)
                ? const Pill('Overdue', tone: AppColors.amber)
                : Pill.status(task.status),
            TaskPage(task.id),
          ),
      for (final d in store.demos)
        (
          d.startsAt,
          d.title,
          '${d.code} · Client demo, ${formatTime(d.startsAt)} (${d.timeZone})',
          null,
          DemoPage(d.id),
        ),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    final shown = entries.where(
      (e) => !e.$1.isBefore(from) && e.$1.isBefore(to),
    );
    final undated = store.openTasks.where((t) => store.dueOf(t) == null);
    return PageFrame(
      autoRefresh: store.refreshTimeline,
      title: 'Timeline',
      children: [
        GlassTabs(
          labels: const ['This week', 'Next week', 'Month', 'Needs date'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        if (_tab == 3) ...[
          if (undated.isEmpty) const EmptyNote('Every open task has a date.'),
          for (final t in undated) TaskCard(t),
        ] else
          AppCard(
            children: [
              if (shown.isEmpty) const EmptyNote('Nothing is due here.'),
              for (final (day, title, detail, pill, page) in shown)
                Row(
                  children: [
                    SizedBox(
                      width: 62,
                      child: Text(
                        formatDay(day).replaceFirst(' ', '\n'),
                        style: AppText.small.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Expanded(
                      child: CardRow(
                        title,
                        detail,
                        pill: pill,
                        onTap: () => open(context, page),
                      ),
                    ),
                  ],
                ),
            ],
          ),
      ],
    );
  }
}
