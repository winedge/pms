import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'attachments.dart';
import 'board.dart';
import 'clients.dart';
import 'comments.dart';
import 'confetti.dart';
import 'dates.dart';
import 'effort.dart';
import 'create.dart';
import 'reminders.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

class WorkPage extends StatefulWidget {
  const WorkPage({super.key});

  @override
  State<WorkPage> createState() => _WorkPageState();
}

class _WorkPageState extends State<WorkPage> {
  int _tab = 0;
  bool _board = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final tasks = (_board ? store.tasks : store.openTasks)
        .where(
          (t) => switch (_tab) {
            0 => t.ownerIds.contains(store.me.id),
            1 => true,
            2 => store.isOverdue(t),
            _ => t.status == TaskStatus.blocked,
          },
        )
        .toList();
    return PageFrame(
      title: 'My Work',
      autoRefresh: store.refreshTasks,
      bottom: !store.projects.any((p) => p.allows('contribute'))
          ? null
          : Row(
              spacing: 8,
              children: [
                Expanded(
                  child: GlassButton(
                    'New task',
                    kind: ButtonKind.plain,
                    onPressed: () => open(context, const NewTaskPage()),
                  ),
                ),
                if (store.openTasks.any((t) => t.allows('edit')))
                  Expanded(
                    flex: 2,
                    child: GlassButton(
                      'Write end-of-day update',
                      onPressed: () => open(context, const DailyUpdatePage()),
                    ),
                  ),
              ],
            ),
      children: [
        GlassTabs(
          labels: const ['Mine', 'Team', 'Overdue', 'Blocked'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
          trailing: ViewSwitch(
            board: _board,
            onChanged: (board) => setState(() => _board = board),
          ),
        ),
        if (_board)
          TaskBoard(tasks)
        else ...[
          if (tasks.isEmpty) const EmptyNote('No open tasks here.'),
          for (final t in tasks) TaskCard(t),
        ],
      ],
    );
  }
}

/// The open tasks behind a figure in Reports.
class TaskListPage extends StatelessWidget {
  const TaskListPage(this.title, this.test, {super.key});
  final String title;
  final bool Function(Task) test;

  @override
  Widget build(BuildContext context) {
    final tasks = AppScope.of(context).openTasks.where(test);
    return PageFrame(
      title: title,
      children: [
        if (tasks.isEmpty) const EmptyNote('No open tasks here.'),
        for (final t in tasks) TaskCard(t),
      ],
    );
  }
}

class TaskCard extends StatelessWidget {
  const TaskCard(this.task, {super.key});
  final Task task;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return AppCard(
      onTap: () => open(context, TaskPage(task.id)),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                '${task.code} · ${store.projectName(task.projectId)}',
                style: AppText.small,
              ),
            ),
            if (task.next.isEmpty)
              Pill.status(task.status)
            else
              PopupMenuButton<TaskStatus>(
                tooltip: 'Change status, now ${task.status.label}',
                onSelected: (s) => changeStatus(context, store, task, s),
                itemBuilder: (_) => [
                  for (final s in task.next)
                    PopupMenuItem(value: s, child: Text(s.label)),
                ],
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Center(
                    widthFactor: 1,
                    child: Pill.status(
                      task.status,
                      icon: Icons.arrow_drop_down,
                    ),
                  ),
                ),
              ),
          ],
        ),
        Text(task.title, style: AppText.strong),
        const SizedBox(height: 4),
        Text(
          '${store.ownersOf(task)}'
          '${task.nextAction == null ? '' : ' · Next: ${task.nextAction}'}',
          style: AppText.small,
        ),
        const SizedBox(height: 8),
        Align(alignment: Alignment.centerLeft, child: DueLabel(store, task)),
      ],
    );
  }
}

/// Moves [t] to [to], asking for the required note first. Finishing a task is
/// celebrated with confetti.
Future<void> changeStatus(
  BuildContext context,
  PmsStore store,
  Task t,
  TaskStatus to,
) async {
  // The card that was tapped may be gone once the change is saved.
  final party =
      to == TaskStatus.done && !MediaQuery.disableAnimationsOf(context)
      ? Overlay.of(context, rootOverlay: true)
      : null;
  final question = t.status.noteFor(to);
  List<String>? note;
  if (question != null) {
    note = await askText(
      context,
      title: to == TaskStatus.done
          ? 'Close ${t.code} for good'
          : 'Move ${t.code} to ${to.label}',
      hint: to == TaskStatus.done
          ? 'Done closes the task for good. Add comments and files first.'
          : null,
      questions: [question],
    );
    if (note == null || !context.mounted) return;
  }
  final saved = await attempt(
    context,
    () => store.setStatus(t, to, note: note?.single),
  );
  if (saved && party != null && party.mounted) showConfetti(party);
}

class TaskPage extends StatelessWidget {
  const TaskPage(this.id, {super.key});
  final String id;

  Future<void> _addDates(BuildContext context, PmsStore store, Task t) async {
    final start = await showDatePicker(
      context: context,
      helpText: 'Confirmed start date',
      initialDate: store.today,
      firstDate: store.today,
      lastDate: DateTime(store.today.year + 2),
    );
    if (start == null || !context.mounted) return;
    final days = await showDialog<int>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('How many working days?'),
        children: [
          for (final n in const [1, 2, 3, 5, 10])
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, n),
              child: Text(n == 1 ? '1 day' : '$n days'),
            ),
        ],
      ),
    );
    if (days == null || !context.mounted) return;
    await attempt(context, () => store.schedule(t, start, days));
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final t = store.tasks.where((t) => t.id == id).firstOrNull;
    if (t == null) return const GonePage();
    final project = store.projects
        .where((p) => p.id == t.projectId)
        .firstOrNull;
    final canEdit = t.allows('edit');
    final contributes = store.canContribute(t.projectId);
    final due = store.dueOf(t);
    final reminder = store.reminderFor(id);
    final demo = store.upcomingDemos
        .where((d) => d.projectId == t.projectId)
        .firstOrNull;
    final updates = store.updates.where((u) => u.taskId == id).toList();
    final activity = store.activity.where((a) => a.recordId == id).toList();
    return RecordScope(
      RecordType.task,
      id,
      child: PageFrame(
        title: 'Task ${t.code}',
        autoRefresh: () => store.refreshRecord(RecordType.task, id),
        bottom: t.isOpen && canEdit
            ? GlassButton(
                reminder == null
                    ? 'Set a reminder'
                    : 'Snooze or change reminder',
                kind: ButtonKind.plain,
                onPressed: () => showReminderSheet(context, t),
              )
            : t.isDone && contributes
            ? GlassButton(
                'Create follow-up task',
                kind: ButtonKind.plain,
                onPressed: () => open(
                  context,
                  NewTaskPage(
                    projectId: t.projectId,
                    title: 'Follow-up to ${t.code}: ${t.title}',
                  ),
                ),
              )
            : null,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  store.projectName(t.projectId).toUpperCase(),
                  style: AppText.eyebrow,
                ),
              ),
              Pill.status(t.status),
            ],
          ),
          const SizedBox(height: 6),
          Text(t.title, style: AppText.title),
          if (t.isDone)
            const Text(
              'This task is finished and closed for good.',
              style: AppText.small,
            ),
          if (t.nextAction != null)
            AppCard(
              children: [
                const Text('NEXT ACTION', style: AppText.eyebrow),
                const SizedBox(height: 4),
                Text(t.nextAction!, style: AppText.strong),
              ],
            ),
          Facts({
            'Client': store.clientName(project?.clientId),
            'Project': store.projectName(t.projectId),
            'Estimate': t.estimate ?? 'None',
            'Reminder': reminder == null || !t.isOpen
                ? 'None'
                : '${formatDateTime(reminder.at)} (${store.timeZone})',
          }),
          AppCard(
            title: t.ownerIds.length > 1 ? 'Owners' : 'Owner',
            trailing: !t.isOpen || !t.allows('reassign')
                ? null
                : TextButton(
                    onPressed: () => showModalBottomSheet<void>(
                      context: context,
                      isScrollControlled: true,
                      builder: (_) => _ReassignSheet(t),
                    ),
                    child: Text(t.ownerIds.isEmpty ? 'Choose' : 'Change'),
                  ),
            children: [Text(store.ownersOf(t))],
          ),
          if (due != null)
            AppCard(
              title: 'Due',
              trailing: !t.isOpen || !canEdit
                  ? null
                  : TextButton(
                      onPressed: () => open(context, ChangeDatesPage(t)),
                      child: const Text('Change dates'),
                    ),
              children: [
                Text(
                  '${formatDay(due)}${store.isOverdue(t) ? ' (overdue)' : ''}',
                ),
              ],
            ),
          if (due == null && canEdit && t.isOpen)
            AppCard(
              title: 'This task has no due date',
              children: [
                const Text(
                  'Add a confirmed start date and length to work it out.',
                  style: AppText.small,
                ),
                const SizedBox(height: 10),
                GlassButton(
                  'Add dates',
                  onPressed: () => _addDates(context, store, t),
                ),
              ],
            ),
          if (t.next.isNotEmpty)
            AppCard(
              title: 'Move to',
              children: [
                const SizedBox(height: 10),
                GlassTabs(
                  labels: [for (final s in t.next) s.label],
                  index: -1,
                  onChanged: (i) => changeStatus(context, store, t, t.next[i]),
                ),
              ],
            ),
          if (contributes)
            AttachmentsCard(
              RecordType.task,
              id,
              canChange: canEdit && !t.isDone,
            ),
          if (demo != null)
            AppCard(
              title: 'Linked client demo',
              children: [
                CardRow(
                  demo.title,
                  '${demo.code} · ${formatDateTime(demo.startsAt)}',
                  onTap: () => open(context, DemoPage(demo.id)),
                ),
              ],
            ),
          AppCard(
            title: 'Daily updates',
            trailing: !contributes
                ? null
                : TextButton(
                    onPressed: () => open(context, DailyUpdatePage(taskId: id)),
                    child: const Text('Add update'),
                  ),
            children: [
              if (updates.isEmpty) const EmptyNote('No updates yet.'),
              for (final u in updates)
                CardRow(
                  u.completed.isEmpty ? 'Blocked' : u.completed,
                  [
                    if (u.progress.isNotEmpty) 'Progress: ${u.progress}',
                    if (u.blockers.isNotEmpty) 'Blockers: ${u.blockers}',
                    if (u.nextAction.isNotEmpty) 'Next: ${u.nextAction}',
                    '${store.nameOf(u.authorId)} · ${formatDateTime(u.at)} (${u.timeZone})',
                  ].join('\n'),
                ),
            ],
          ),
          if (contributes && t.isDone) EffortCard(RecordType.task, id),
          CommentsCard(RecordType.task, id, canAdd: canEdit && !t.isDone),
          if (activity.isNotEmpty)
            AppCard(
              title: 'Changes',
              children: [
                for (final a in activity)
                  CardRow(
                    a.text,
                    '${store.nameOf(a.byId)} · ${formatDateTime(a.at)}',
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _ReassignSheet extends StatefulWidget {
  const _ReassignSheet(this.task);
  final Task task;

  @override
  State<_ReassignSheet> createState() => _ReassignSheetState();
}

class _ReassignSheetState extends State<_ReassignSheet> {
  final _form = GlobalKey<FormState>();
  final _reason = TextEditingController();
  late var _ownerIds = widget.task.ownerIds;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save(PmsStore store) async {
    if (!_form.currentState!.validate()) return;
    final saved = await attempt(
      context,
      () => store.reassign(widget.task, _ownerIds, _reason.text.trim()),
    );
    if (saved && mounted) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final people = store.assignableIn(widget.task.projectId);
    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Owners of ${widget.task.code}', style: AppText.title),
              Field(
                'One owner is enough to move the task',
                PeoplePicker(
                  [
                    ...people,
                    // An owner who left the project can still be taken off.
                    for (final id in widget.task.ownerIds)
                      if (!people.any((p) => p.id == id))
                        ...store.people.where((p) => p.id == id),
                  ],
                  chosen: widget.task.ownerIds,
                  onChanged: (v) => setState(() => _ownerIds = v),
                ),
              ),
              Field(
                'Reason',
                TextFormField(
                  controller: _reason,
                  validator: notEmpty,
                  maxLength: 500,
                  maxLines: null,
                  textCapitalization: TextCapitalization.sentences,
                ),
              ),
              const SizedBox(height: 12),
              GlassButton(
                'Save owners',
                onPressed:
                    store.busy ||
                        setEquals(
                          _ownerIds.toSet(),
                          widget.task.ownerIds.toSet(),
                        )
                    ? null
                    : () => _save(store),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class DailyUpdatePage extends StatefulWidget {
  const DailyUpdatePage({super.key, this.taskId});
  final String? taskId;

  @override
  State<DailyUpdatePage> createState() => _DailyUpdatePageState();
}

class _DailyUpdatePageState extends State<DailyUpdatePage> {
  final _form = GlobalKey<FormState>();
  final _completed = TextEditingController();
  final _progress = TextEditingController();
  final _blockers = TextEditingController();
  final _next = TextEditingController();
  String? _taskId;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_taskId != null) return;
    final store = AppScope.of(context);
    _taskId =
        widget.taskId ??
        (store.nextMove ??
                store.openTasks.where((t) => t.allows('edit')).firstOrNull)
            ?.id;
    _fillNext(store);
  }

  void _fillNext(PmsStore store) =>
      _next.text = _taskId == null ? '' : store.task(_taskId!).nextAction ?? '';

  @override
  void dispose() {
    for (final c in [_completed, _progress, _blockers, _next]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(PmsStore store) async {
    if (!_form.currentState!.validate()) return;
    final code = store.task(_taskId!).code;
    final saved = await attempt(
      context,
      () => store.addUpdate(
        DailyUpdate(
          authorId: store.me.id,
          taskId: _taskId!,
          completed: _completed.text.trim(),
          progress: _progress.text.trim(),
          blockers: _blockers.text.trim(),
          nextAction: _next.text.trim(),
          at: store.now,
          timeZone: store.timeZone,
        ),
      ),
    );
    if (!saved || !mounted) return;
    showNote(context, 'Update saved for $code');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final tasks = store.tasks
        .where((t) => (t.isOpen && t.allows('edit')) || t.id == _taskId)
        .toList();
    return Form(
      key: _form,
      child: PageFrame(
        title: 'End-of-day update',
        bottom: GlassButton('Save update', onPressed: () => _save(store)),
        children: [
          Field(
            'Task',
            DropdownButtonFormField(
              initialValue: _taskId,
              isExpanded: true,
              validator: notEmpty,
              items: [
                for (final t in tasks)
                  DropdownMenuItem(
                    value: t.id,
                    child: Text(
                      '${t.code} · ${t.title}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() {
                _taskId = v;
                _fillNext(store);
              }),
            ),
          ),
          Field(
            'Completed today',
            TextFormField(
              controller: _completed,
              validator: (v) => (v! + _blockers.text).trim().isEmpty
                  ? 'Add completed work or a blocker'
                  : null,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
            ),
          ),
          Field(
            'Progress (optional)',
            TextFormField(
              controller: _progress,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
            ),
          ),
          Field(
            'Blockers or decisions',
            TextFormField(
              controller: _blockers,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
            ),
          ),
          Field(
            'Next workday action (optional)',
            TextFormField(
              controller: _next,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            'Saved with the time and time zone (${store.timeZone}).',
            style: AppText.small,
          ),
        ],
      ),
    );
  }
}
