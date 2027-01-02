import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'attachments.dart';
import 'comments.dart';
import 'create.dart';
import 'projects.dart';
import 'requests.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';
import 'work.dart';

Pill _statusPill(DemoStatus s) => Pill(
  s.label,
  tone: switch (s) {
    DemoStatus.completed => AppColors.emerald,
    DemoStatus.canceled || DemoStatus.noShow => AppColors.amber,
    _ => AppColors.slate,
  },
);

class ClientsPage extends StatefulWidget {
  const ClientsPage({super.key});

  @override
  State<ClientsPage> createState() => _ClientsPageState();
}

class _ClientsPageState extends State<ClientsPage> {
  int _tab = 0;

  Future<void> _call(BuildContext context, String phone) async {
    var opened = false;
    try {
      opened = await launchUrl(
        Uri(scheme: 'tel', path: phone.replaceAll(RegExp(r'[^\d+]'), '')),
      );
    } on PlatformException {
      // This device can't make calls.
    }
    if (!opened && context.mounted) showNote(context, 'Call $phone');
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final done = store.demos.where((d) => !d.isScheduled);
    return PageFrame(
      title: 'Clients & Demos',
      bottom: !store.projects.any((p) => p.canAddDemo)
          ? null
          : GlassButton(
              'New demo',
              onPressed: () => open(context, const NewDemoPage()),
            ),
      children: [
        GlassTabs(
          labels: const ['Upcoming demos', 'Past demos', 'Clients'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        if (store.isAdmin)
          CardRow('Task requests', switch (store.waitingRequests.length) {
            0 => 'None waiting',
            final n => '$n waiting for your decision',
          }, onTap: () => open(context, const RequestsPage())),
        ...switch (_tab) {
          0 => [
            if (store.upcomingDemos.isEmpty)
              const EmptyNote('No demos are planned.'),
            for (final d in store.upcomingDemos) DemoCard(d),
          ],
          1 => [
            if (done.isEmpty) const EmptyNote('No past demos yet.'),
            for (final d in done) DemoCard(d),
          ],
          _ => [
            if (store.clients.isEmpty) const EmptyNote('No clients yet.'),
            for (final c in store.clients)
              AppCard(
                key: ValueKey(c.id),
                title: c.name,
                trailing: !c.allows('edit')
                    ? null
                    : IconButton(
                        tooltip: 'Edit ${c.name}',
                        icon: const Icon(Icons.edit_outlined, size: 20),
                        onPressed: store.busy
                            ? null
                            : () => open(context, EditClientPage(c)),
                      ),
                children: [
                  if (c.contactPhone case final phone?)
                    Row(
                      children: [
                        Expanded(
                          child: CardRow(c.contactName ?? 'Contact', phone),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: () => _call(context, phone),
                          icon: const Icon(Icons.call, size: 18),
                          label: const Text('Call'),
                        ),
                      ],
                    )
                  else if (c.contactName case final name?)
                    Text('Contact: $name', style: AppText.small),
                  if (!store.projects.any((p) => p.clientId == c.id))
                    const Text('No projects yet.', style: AppText.small),
                  for (final p in store.projects.where(
                    (p) => p.clientId == c.id,
                  ))
                    CardRow(
                      p.name,
                      'Owner ${store.nameOf(p.ownerId)}',
                      onTap: () => open(context, ProjectPage(p.id)),
                    ),
                ],
              ),
          ],
        },
      ],
    );
  }
}

class DemoCard extends StatelessWidget {
  const DemoCard(this.demo, {super.key});
  final Demo demo;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final ready = demo.checklist.where((c) => c.done).length;
    return AppCard(
      title: demo.title,
      trailing: !demo.isScheduled
          ? _statusPill(demo.status)
          : Pill('$ready of ${demo.checklist.length} ready'),
      onTap: () => open(context, DemoPage(demo.id)),
      children: [
        Text(
          '${demo.code} · ${store.clientName(demo.clientId)}\n'
          '${formatDateTime(demo.startsAt)} (${demo.timeZone})\n'
          'Owner ${store.nameOf(demo.ownerId)}',
          style: AppText.small,
        ),
      ],
    );
  }
}

class DemoPage extends StatefulWidget {
  const DemoPage(this.id, {super.key});
  final String id;

  @override
  State<DemoPage> createState() => _DemoPageState();
}

class _DemoPageState extends State<DemoPage> {
  int _notes = 0;

  Future<void> _reschedule(PmsStore store, Demo d) async {
    final at = await pickDateTime(context, store.now);
    if (at == null || !mounted) return;
    final reason = await askText(
      context,
      title: 'Move ${d.code} to ${formatDateTime(at)}',
      questions: const ['Why is it moving?'],
      action: 'Reschedule',
    );
    if (reason == null || !mounted) return;
    Demo? moved;
    final saved = await attempt(
      context,
      () async => moved = await store.rescheduleDemo(d, at, reason.single),
    );
    if (saved && mounted) {
      showNote(context, 'New demo ${moved!.code} created');
    }
  }

  Future<void> _cancel(PmsStore store, Demo d) async {
    final reason = await askText(
      context,
      title: 'Cancel ${d.code}?',
      questions: const ['Why is it canceled?'],
      action: 'Cancel demo',
    );
    if (reason == null || !mounted) return;
    await attempt(context, () => store.cancelDemo(d, reason.single));
  }

  Future<void> _noShow(PmsStore store, Demo d) async {
    final answers = await askText(
      context,
      title: 'No-show for ${d.code}',
      questions: const ['Who missed it?', 'What happens next?'],
    );
    if (answers == null || !mounted) return;
    await attempt(context, () => store.markNoShow(d, answers[0], answers[1]));
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final d = store.demos.where((d) => d.id == widget.id).firstOrNull;
    if (d == null) return const GonePage();
    final followUp = store.tasks
        .where((t) => t.id == d.followUpTaskId)
        .firstOrNull;
    return RecordScope(
      RecordType.demo,
      d.id,
      child: PageFrame(
        title: 'Demo ${d.code}',
        autoRefresh: () => store.refreshRecord(RecordType.demo, d.id),
        bottom: !d.isScheduled || !d.allows('complete')
            ? null
            : GlassButton(
                'Record outcome',
                onPressed: () => open(context, OutcomePage(d.id)),
              ),
        children: [
          Text(
            store.clientName(d.clientId).toUpperCase(),
            style: AppText.eyebrow,
          ),
          const SizedBox(height: 6),
          Text(d.title, style: AppText.title),
          if (!d.isScheduled)
            AppCard(
              title: d.status == DemoStatus.completed
                  ? 'Meeting minutes'
                  : 'What happened',
              trailing: _statusPill(d.status),
              children: [
                Text(d.minutes ?? d.reason ?? ''),
                if (d.nextAction != null) Text('Next: ${d.nextAction}'),
              ],
            ),
          if (d.decisions.isNotEmpty)
            AppCard(
              title: 'Decisions',
              children: [for (final x in d.decisions) _decisionRow(store, x)],
            ),
          for (final other in store.demos.where(
            (o) => o.id == d.rescheduledFromId || o.rescheduledFromId == d.id,
          ))
            AppCard(
              children: [
                CardRow(
                  other.id == d.rescheduledFromId
                      ? 'Moved from ${other.code}'
                      : 'Moved to ${other.code}',
                  formatDateTime(other.startsAt),
                  onTap: () => open(context, DemoPage(other.id)),
                ),
              ],
            ),
          Facts({
            'When': '${formatDateTime(d.startsAt)} (${d.timeZone})',
            'Project': store.projectName(d.projectId),
            'Owner': store.nameOf(d.ownerId),
            'Attendees': d.attendees.map((a) => a.label).join(', '),
            'Agenda': d.agenda.join('\n'),
          }),
          if (d.allows('edit'))
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () => open(context, EditDemoPage(d)),
                icon: const Icon(Icons.edit_outlined, size: 18),
                label: Text(d.isScheduled ? 'Edit demo' : 'Edit notes'),
              ),
            ),
          AppCard(
            title: 'Environment ready',
            trailing: Text(
              '${d.checklist.where((c) => c.done).length} of ${d.checklist.length}',
              style: AppText.small,
            ),
            children: [
              for (final c in d.checklist)
                CheckboxListTile(
                  value: c.done,
                  onChanged: !d.isScheduled || !d.allows('edit')
                      ? null
                      : (_) => attempt(context, () => store.toggleCheck(d, c)),
                  title: Text(c.label),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                ),
            ],
          ),
          const SizedBox(height: 12),
          GlassTabs(
            labels: const ['Client notes', 'Internal notes'],
            index: _notes,
            onChanged: (i) => setState(() => _notes = i),
          ),
          AppCard(
            children: [
              Text(
                _notes == 0
                    ? 'The client can see this'
                    : 'Only your team can see this',
                style: AppText.small,
              ),
              const SizedBox(height: 4),
              Text(
                (_notes == 0 ? d.clientNotes : d.internalNotes) ?? 'No notes.',
              ),
            ],
          ),
          AppCard(
            title: 'Follow-up',
            children: [
              if (followUp != null)
                CardRow(
                  followUp.title,
                  '${followUp.code} · ${store.ownersOf(followUp)}',
                  pill: DueLabel(store, followUp),
                  onTap: () => open(context, TaskPage(followUp.id)),
                )
              else
                Text(
                  d.noFollowUpReason == null
                      ? 'Not decided yet.'
                      : 'No follow-up needed: ${d.noFollowUpReason}',
                ),
            ],
          ),
          if (d.isScheduled && d.allows('cancel'))
            AppCard(
              title: 'Change of plan?',
              children: [
                if (!d.allows('complete'))
                  const Text(
                    'You can record the outcome or a no-show after the start time.',
                    style: AppText.small,
                  ),
                CardRow(
                  'Reschedule',
                  'Creates a new demo linked to this one',
                  onTap: () => _reschedule(store, d),
                ),
                if (d.allows('noShow'))
                  CardRow(
                    'Record a no-show',
                    'Someone did not attend',
                    onTap: () => _noShow(store, d),
                  ),
                CardRow(
                  'Cancel demo',
                  'Keeps the record with your reason',
                  onTap: () => _cancel(store, d),
                ),
              ],
            ),
          if (d.allows('edit')) AttachmentsCard(RecordType.demo, d.id),
          CommentsCard(RecordType.demo, d.id, canAdd: d.allows('edit')),
        ],
      ),
    );
  }
}

Widget _decisionRow(PmsStore store, Decision d, {Widget? trailing}) => CardRow(
  d.text,
  [
    d.ownerId == null ? 'No owner yet' : store.nameOf(d.ownerId),
    if (d.due != null) 'Due ${formatDay(d.due!)}',
  ].join(' · '),
  pill: trailing,
);

class OutcomePage extends StatefulWidget {
  const OutcomePage(this.id, {super.key});
  final String id;

  @override
  State<OutcomePage> createState() => _OutcomePageState();
}

class _OutcomePageState extends State<OutcomePage> {
  final _form = GlobalKey<FormState>();
  final _outcome = TextEditingController();
  final _reason = TextEditingController();
  final _title = TextEditingController();
  String? _ownerId;
  DateTime? _start;
  int? _days;
  final _decisions = <Decision>[];
  int _tab = 0;

  Future<void> _addDecision(PmsStore store) async {
    final d = await showDialog<Decision>(
      context: context,
      builder: (_) => _DecisionDialog(store, store.demo(widget.id).projectId),
    );
    if (d != null && mounted) setState(() => _decisions.add(d));
  }

  @override
  void dispose() {
    _outcome.dispose();
    _reason.dispose();
    _title.dispose();
    super.dispose();
  }

  Future<void> _save(PmsStore store) async {
    if (!_form.currentState!.validate()) return;
    final d = store.demo(widget.id);
    final saved = await attempt(
      context,
      () => store.completeDemo(
        d,
        _outcome.text.trim(),
        decisions: _decisions,
        followUp: _tab == 0
            ? FollowUp(_title.text.trim(), _ownerId!, _start!, _days!)
            : null,
        reason: _tab == 1 ? _reason.text.trim() : null,
      ),
    );
    if (!saved || !mounted) return;
    showNote(context, 'Demo ${d.code} completed');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final d = store.demos.where((d) => d.id == widget.id).firstOrNull;
    if (d == null) return const GonePage();
    return Form(
      key: _form,
      child: PageFrame(
        title: 'Record outcome',
        bottom: GlassButton('Complete demo', onPressed: () => _save(store)),
        children: [
          Text('${d.code} · ${d.title}', style: AppText.small),
          Field(
            'Meeting minutes',
            TextFormField(
              controller: _outcome,
              validator: notEmpty,
              minLines: 3,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'What was shown, asked and agreed?',
              ),
            ),
          ),
          AppCard(
            title: 'Decisions',
            trailing: TextButton(
              onPressed: () => _addDecision(store),
              child: const Text('Add decision'),
            ),
            children: [
              if (_decisions.isEmpty)
                const Text('Optional', style: AppText.small),
              for (final x in _decisions)
                _decisionRow(
                  store,
                  x,
                  trailing: IconButton(
                    tooltip: 'Remove decision',
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => setState(() => _decisions.remove(x)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          GlassTabs(
            labels: const ['Follow-up needed', 'No follow-up'],
            index: _tab,
            onChanged: (i) => setState(() => _tab = i),
          ),
          if (_tab == 0) ...[
            Field(
              'Follow-up task',
              TextFormField(
                controller: _title,
                validator: notEmpty,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  hintText: 'What needs to happen next?',
                ),
              ),
            ),
            Field(
              'Owner',
              PersonPicker(
                store.assignableIn(d.projectId),
                onChanged: (v) => _ownerId = v,
              ),
            ),
            Field(
              'Start date',
              DayField(store.today, onChanged: (v) => _start = v),
            ),
            Field('Working days', DaysPicker(onChanged: (v) => _days = v)),
          ] else
            Field(
              'Why is no follow-up needed?',
              TextFormField(
                controller: _reason,
                validator: notEmpty,
                maxLines: null,
                textCapitalization: TextCapitalization.sentences,
              ),
            ),
        ],
      ),
    );
  }
}

class _DecisionDialog extends StatefulWidget {
  const _DecisionDialog(this.store, this.projectId);
  final PmsStore store;
  final String projectId;

  @override
  State<_DecisionDialog> createState() => _DecisionDialogState();
}

class _DecisionDialogState extends State<_DecisionDialog> {
  String _text = '';
  String? _ownerId;
  DateTime? _due;

  Future<void> _pickDue() async {
    final today = widget.store.today;
    final day = await showDatePicker(
      context: context,
      initialDate: _due ?? today,
      firstDate: today,
      lastDate: DateTime(today.year + 2),
    );
    if (day != null && mounted) setState(() => _due = day);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Add decision'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        TextField(
          autofocus: true,
          maxLines: null,
          textCapitalization: TextCapitalization.sentences,
          decoration: const InputDecoration(
            labelText: 'Decision or open question',
          ),
          onChanged: (v) => setState(() => _text = v.trim()),
        ),
        const SizedBox(height: 14),
        DropdownButtonFormField<String>(
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Owner (optional)'),
          items: [
            for (final p in widget.store.membersOf(widget.projectId))
              DropdownMenuItem(value: p.id, child: Text(p.name)),
          ],
          onChanged: (v) => _ownerId = v,
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: _pickDue,
          icon: const Icon(Icons.event, size: 20),
          label: Text(
            _due == null ? 'Due date (optional)' : 'Due ${formatDay(_due!)}',
          ),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      TextButton(
        onPressed: _text.isEmpty
            ? null
            : () => Navigator.pop(context, Decision(_text, _ownerId, _due)),
        child: const Text('Add'),
      ),
    ],
  );
}
