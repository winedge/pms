import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

class RemindersPage extends StatefulWidget {
  const RemindersPage({super.key});

  @override
  State<RemindersPage> createState() => _RemindersPageState();
}

class _RemindersPageState extends State<RemindersPage> {
  int _tab = 0;

  Future<void> _dismiss(PmsStore store, Reminder r) async {
    final reason = await askText(
      context,
      title: 'Dismiss this reminder?',
      questions: const ['Why is it no longer needed?'],
      action: 'Dismiss',
    );
    if (reason == null || !mounted) return;
    await attempt(context, () => store.dismiss(r, reason.single));
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    // The server moves a snoozed reminder to its new time, so it is upcoming.
    final tabs = ['Due', if (!store.live) 'Snoozed', 'Upcoming', 'Dismissed'];
    final shown = store.reminders.where((r) {
      if (r.state == ReminderState.dismissed) return tabs[_tab] == 'Dismissed';
      if (!store.live && !store.task(r.recordId).isOpen) return false;
      if (store.isDue(r)) return _tab == 0;
      return tabs[_tab] ==
          (r.state == ReminderState.snoozed ? 'Snoozed' : 'Upcoming');
    }).toList()..sort((a, b) => a.at.compareTo(b.at));
    return PageFrame(
      title: 'Reminders',
      children: [
        GlassTabs(
          labels: tabs,
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        if (shown.isEmpty) const EmptyNote('No reminders here.'),
        for (final r in shown)
          AppCard(
            key: ValueKey((r.id, r.recordId, r.at)),
            children: [
              Text(r.text, style: AppText.strong),
              Text(
                '${r.code} · ${store.nameOf(r.ownerId)}\n'
                '${formatDateTime(r.at)} (${store.timeZone})',
                style: AppText.small,
              ),
              const SizedBox(height: 12),
              Row(
                spacing: 8,
                children: [
                  Expanded(
                    child: GlassButton(
                      'Open',
                      onPressed: () =>
                          open(context, recordPage(r.type, r.recordId)),
                    ),
                  ),
                  if (r.state != ReminderState.dismissed) ...[
                    Expanded(
                      child: GlassButton(
                        'Snooze',
                        kind: ButtonKind.plain,
                        onPressed: () => showReminderSheet(context, null, r),
                      ),
                    ),
                    Expanded(
                      child: GlassButton(
                        'Dismiss',
                        kind: ButtonKind.plain,
                        onPressed: () => _dismiss(store, r),
                      ),
                    ),
                  ],
                ],
              ),
            ],
          ),
      ],
    );
  }
}

/// Snooze choices, or a chosen date and time. Creates the reminder if needed.
void showReminderSheet(BuildContext context, Task? task, [Reminder? reminder]) {
  final PmsStore store = AppScope.of(context);
  final current = reminder ?? store.reminderFor(task!.id);
  final now = store.now;
  final tomorrow = DateTime(now.year, now.month, now.day + 1, 9);
  Future<void> set(DateTime at) async {
    final saved = await attempt(
      context,
      () => current == null
          ? store.setReminder(task!, at)
          : store.snooze(current, at),
    );
    if (!saved || !context.mounted) return;
    showNote(context, 'Reminder set for ${formatDateTime(at)}');
  }

  showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (label, at) in [
            ('In 1 hour', now.add(const Duration(hours: 1))),
            ('Tomorrow at 9:00 AM', tomorrow),
          ])
            ListTile(
              leading: const Icon(Icons.schedule),
              title: Text(label),
              onTap: () {
                Navigator.pop(sheet);
                set(at);
              },
            ),
          ListTile(
            leading: const Icon(Icons.calendar_today_outlined),
            title: const Text('Choose a date and time'),
            onTap: () async {
              Navigator.pop(sheet);
              final at = await pickDateTime(context, store.today);
              if (at == null || !context.mounted) return;
              at.isAfter(store.now)
                  ? set(at)
                  : showNote(context, 'Please choose a time in the future.');
            },
          ),
        ],
      ),
    ),
  );
}
