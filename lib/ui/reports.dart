import 'package:flutter/material.dart';

import '../data/models.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';
import 'work.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final openTasks = store.openTasks;
    final resolved = store.issues.where((i) => i.resolved).length;
    Widget bar(String label, bool Function(Task) test, {int? of}) => _Bar(
      label,
      openTasks.where(test).length,
      of ?? openTasks.length,
      () => open(context, TaskListPage(label, test)),
    );
    return PageFrame(
      title: 'Reports',
      children: [
        GlassTabs(
          labels: const ['Overview', 'By person', 'By project'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        AppCard(
          title: const [
            'Tasks and issues today',
            'Open tasks by person',
            'Open tasks by project',
          ][_tab],
          children: [
            const SizedBox(height: 6),
            ...switch (_tab) {
              0 => [
                bar('Open tasks', (_) => true, of: store.tasks.length),
                bar('Overdue', store.isOverdue),
                bar('Blocked', (t) => t.status == TaskStatus.blocked),
                bar('Needs review', (t) => t.status == TaskStatus.needsReview),
                bar('Needs date', (t) => store.dueOf(t) == null),
                _Bar(
                  'Issues resolved',
                  resolved,
                  store.issues.length,
                  () => goTo(context, AppPage.issues),
                ),
              ],
              1 => [
                for (final p in store.people)
                  bar(p.name, (t) => t.ownerIds.contains(p.id)),
              ],
              _ => [
                for (final p in store.projects)
                  bar(p.name, (t) => t.projectId == p.id),
              ],
            },
            const SizedBox(height: 6),
            Text(
              'As of ${formatDay(store.today)}${store.live ? '' : ' · Sample data'}. Tap a line to see its records.',
              style: AppText.small,
            ),
          ],
        ),
      ],
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar(this.label, this.value, this.total, this.onTap);
  final String label;
  final int value, total;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(child: Text(label)),
              Text('$value of $total', style: AppText.strong),
              const Icon(Icons.chevron_right, size: 20, color: AppColors.slate),
            ],
          ),
          const SizedBox(height: 6),
          ProgressLine(total == 0 ? 0 : value / total),
        ],
      ),
    ),
  );
}
