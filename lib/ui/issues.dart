import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'attachments.dart';
import 'comments.dart';
import 'effort.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';
import 'work.dart';

Pill _statusPill(Issue i) => i.resolved
    ? const Pill('Resolved', tone: AppColors.emerald)
    : const Pill('Open', tone: AppColors.amber);

class IssuesPage extends StatefulWidget {
  const IssuesPage({super.key});

  @override
  State<IssuesPage> createState() => _IssuesPageState();
}

class _IssuesPageState extends State<IssuesPage> {
  int _tab = 0;
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final shown = store
        .searchIssues(_query)
        .where((i) => _tab == 0 || i.resolved == (_tab == 2));
    return PageFrame(
      title: 'Issues & History',
      bottom: !store.projects.any((p) => p.allows('contribute'))
          ? null
          : GlassButton(
              'New issue',
              onPressed: () => open(context, const NewIssuePage()),
            ),
      children: [
        GlassTabs(
          labels: const ['All', 'Open', 'Resolved'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        const SizedBox(height: 12),
        TextField(
          // Keeps the typed text when the tab changes.
          key: const ValueKey('search'),
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            labelText: 'Search issues',
            hintText: 'Title, ID, product, component or project',
            prefixIcon: Icon(Icons.search),
          ),
          onChanged: (v) => setState(() => _query = v),
        ),
        if (shown.isEmpty) const EmptyNote('No issues found.'),
        for (final i in shown) IssueCard(i),
      ],
    );
  }
}

class IssueCard extends StatelessWidget {
  const IssueCard(this.issue, {super.key});
  final Issue issue;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return AppCard(
      onTap: () => open(context, IssuePage(issue.id)),
      title: issue.title,
      trailing: Padding(
        padding: const EdgeInsets.only(left: 8),
        child: _statusPill(issue),
      ),
      children: [
        Text(
          '${issue.code} · ${store.projectName(issue.projectId)} · ${issue.component}\n'
          'Opened ${formatDay(issue.createdAt)} ${issue.createdAt.year} · ${store.nameOf(issue.assigneeId)}',
          style: AppText.small,
        ),
      ],
    );
  }
}

class IssuePage extends StatefulWidget {
  const IssuePage(this.id, {super.key});
  final String id;

  @override
  State<IssuePage> createState() => _IssuePageState();
}

class _IssuePageState extends State<IssuePage> {
  int _tab = 0;

  Future<void> _resolve(PmsStore store, Issue i) async {
    final fix = await askText(
      context,
      title: 'Resolve ${i.code}',
      questions: const ['What fixed it?'],
      action: 'Resolve',
    );
    if (fix == null || !mounted) return;
    await attempt(context, () => store.resolveIssue(i, fix.single));
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final i = store.issues.where((i) => i.id == widget.id).firstOrNull;
    if (i == null) return const GonePage();
    final canEdit = i.allows('edit');
    final linked = store.issues.where(
      (o) =>
          i.relatedIssueIds.contains(o.id) || o.relatedIssueIds.contains(i.id),
    );
    String when(DateTime d) => '${formatDay(d)} ${d.year}, ${formatTime(d)}';
    final events = <(DateTime, String, String)>[
      // The server's history already has these.
      if (!store.live) ...[
        (i.createdAt, 'Issue opened', store.nameOf(i.creatorId)),
        for (final c in store.commentsOn(i.id))
          (c.at, 'Comment added', store.nameOf(c.authorId)),
        if (i.resolvedAt != null)
          (i.resolvedAt!, 'Issue resolved', store.nameOf(i.assigneeId)),
        if (i.verifiedAt != null)
          (i.verifiedAt!, 'Fix verified', store.nameOf(i.verifiedById)),
      ],
      for (final a in store.activity.where((a) => a.recordId == i.id))
        (a.at, a.text, store.nameOf(a.byId)),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
    return RecordScope(
      RecordType.issue,
      i.id,
      child: PageFrame(
        title: 'Issue ${i.code}',
        autoRefresh: () => store.refreshRecord(RecordType.issue, i.id),
        bottom: !i.resolved && i.allows('resolve')
            ? GlassButton('Resolve issue', onPressed: () => _resolve(store, i))
            : !i.resolved || i.resolutionVerified || !i.allows('verify')
            ? null
            : GlassButton(
                'Confirm the fix works',
                onPressed: () => attempt(context, () => store.verifyIssue(i)),
              ),
        children: [
          GlassTabs(
            labels: const ['Details', 'History', 'Comments'],
            index: _tab,
            onChanged: (v) => setState(() => _tab = v),
          ),
          const SizedBox(height: 14),
          Text(i.title, style: AppText.title),
          const SizedBox(height: 8),
          Align(alignment: Alignment.centerLeft, child: _statusPill(i)),
          ...switch (_tab) {
            0 => [
              if (i.resolution != null)
                AppCard(
                  title: i.resolutionVerified
                      ? 'Verified fix'
                      : 'Fix, not verified yet',
                  children: [Text(i.resolution!)],
                ),
              if (i.description != null)
                AppCard(title: 'Description', children: [Text(i.description!)]),
              Facts({
                if (i.severity != null) 'Severity': i.severity!.label,
                'Project': store.projectName(i.projectId),
                'Product': i.product,
                'Component': i.component,
                'Created by': store.nameOf(i.creatorId),
                'Assigned to': store.nameOf(i.assigneeId),
                if (i.contributorIds.isNotEmpty)
                  'Helped by': i.contributorIds
                      .map((id) => store.nameOf(id))
                      .join(', '),
                'Opened': when(i.createdAt),
                if (i.resolvedAt != null) 'Resolved': when(i.resolvedAt!),
                if (i.verifiedAt != null)
                  'Verified':
                      '${store.nameOf(i.verifiedById)}, ${when(i.verifiedAt!)}',
                'Time zone': store.timeZone,
              }),
              if (linked.isNotEmpty || i.relatedTaskIds.isNotEmpty)
                AppCard(
                  title: 'Linked records',
                  children: [
                    for (final o in linked)
                      CardRow(
                        o.title,
                        o.code,
                        pill: _statusPill(o),
                        onTap: () => open(context, IssuePage(o.id)),
                      ),
                    for (final t in store.tasks.where(
                      (t) => i.relatedTaskIds.contains(t.id),
                    ))
                      CardRow(
                        t.title,
                        t.code,
                        pill: Pill.status(t.status),
                        onTap: () => open(context, TaskPage(t.id)),
                      ),
                  ],
                ),
              if (canEdit) AttachmentsCard(RecordType.issue, i.id),
              if (canEdit && i.resolved)
                EffortCard(RecordType.issue, i.id, product: i.product),
            ],
            1 => [
              AppCard(
                children: [
                  for (final (at, text, who) in events)
                    CardRow(text, '$who · ${when(at)}'),
                ],
              ),
            ],
            _ => [CommentsCard(RecordType.issue, i.id, canAdd: canEdit)],
          },
        ],
      ),
    );
  }
}

class NewIssuePage extends StatefulWidget {
  const NewIssuePage({super.key});

  @override
  State<NewIssuePage> createState() => _NewIssuePageState();
}

class _NewIssuePageState extends State<NewIssuePage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _component = TextEditingController();
  final _description = TextEditingController();
  final _product = TextEditingController();
  RepeatCheck? _check;
  Severity? _severity;
  final _reviewed = <String>{};

  /// True links the earlier issue as a repeat; false keeps them separate.
  final _repeat = <String, bool>{};
  String? _projectId, _assigneeId;

  @override
  void dispose() {
    _title.dispose();
    _component.dispose();
    _description.dispose();
    _product.dispose();
    super.dispose();
  }

  Future<void> _review(Issue i) async {
    await open(context, IssuePage(i.id));
    if (mounted) setState(() => _reviewed.add(i.id));
  }

  /// The earlier check no longer fits once one of its inputs changes.
  void _changed([Object? _]) => setState(() {
    _check = null;
    _reviewed.clear();
    _repeat.clear();
  });

  Future<void> _findRepeats(PmsStore store) async {
    if (!_form.currentState!.validate()) return;
    RepeatCheck? check;
    final done = await attempt(
      context,
      () async => check = await store.checkRepeats(
        title: _title.text.trim(),
        projectId: _projectId!,
        product: _product.text.trim(),
        component: _component.text.trim(),
      ),
    );
    if (!done || !mounted) return;
    setState(() => _check = check);
    if (check!.matches.isEmpty) await _create(store, check!);
  }

  Future<void> _create(PmsStore store, RepeatCheck check) async {
    if (!_form.currentState!.validate()) return;
    Issue? issue;
    final saved = await attempt(
      context,
      () async => issue = await store.createIssue(
        check: check,
        product: _product.text.trim(),
        title: _title.text.trim(),
        projectId: _projectId!,
        component: _component.text.trim(),
        description: _description.text.trim(),
        severity: _severity!,
        assigneeId: _assigneeId!,
        linkTo: check.matches.where((i) => _repeat[i.id]!).firstOrNull?.id,
      ),
    );
    if (!saved || !mounted) return;
    showNote(context, 'Issue ${issue!.code} created');
    Navigator.of(
      context,
    ).pushReplacement(MaterialPageRoute(builder: (_) => IssuePage(issue!.id)));
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final check = _check;
    final similar = check?.matches ?? const <Issue>[];
    final products = {
      for (final i in store.issues)
        if (i.projectId == _projectId) i.product,
    }.toList()..sort();
    final open = similar.where((i) => !_repeat.containsKey(i.id)).firstOrNull;
    final read = open != null && _reviewed.contains(open.id);
    return Form(
      key: _form,
      child: PageFrame(
        title: 'New issue',
        bottom: check == null
            ? GlassButton(
                'Check for earlier issues',
                onPressed: store.busy ? null : () => _findRepeats(store),
              )
            : open == null
            ? GlassButton(
                'Create issue',
                onPressed: store.busy ? null : () => _create(store, check),
              )
            : GlassButton(
                read
                    ? 'Is this a repeat of ${open.code}?'
                    : 'Review ${open.code} to continue',
                onPressed: read ? null : () => _review(open),
              ),
        children: [
          Field(
            'Title',
            TextFormField(
              controller: _title,
              validator: notEmpty,
              textCapitalization: TextCapitalization.sentences,
              onChanged: _changed,
            ),
          ),
          Field(
            'Project',
            DropdownButtonFormField(
              isExpanded: true,
              validator: notEmpty,
              items: [
                for (final p in store.projects)
                  if (p.allows('contribute'))
                    DropdownMenuItem(
                      value: p.id,
                      child: Text(p.name, overflow: TextOverflow.ellipsis),
                    ),
              ],
              onChanged: (v) {
                _projectId = v;
                _assigneeId = null;
                _product.text = store.project(v!).product ?? '';
                _changed();
              },
            ),
          ),
          Field(
            'Product',
            TextFormField(
              controller: _product,
              validator: notEmpty,
              textCapitalization: TextCapitalization.words,
              onChanged: _changed,
            ),
          ),
          // The same spelling matters: earlier issues are found by product.
          if (products.isNotEmpty)
            Wrap(
              spacing: 8,
              children: [
                for (final name in products)
                  ActionChip(
                    label: Text(name),
                    onPressed: () {
                      _product.text = name;
                      _changed();
                    },
                  ),
              ],
            ),
          Field(
            'Component',
            TextFormField(
              controller: _component,
              validator: notEmpty,
              textCapitalization: TextCapitalization.sentences,
              onChanged: _changed,
            ),
          ),
          Field(
            'Description',
            TextFormField(
              controller: _description,
              validator: notEmpty,
              minLines: 3,
              maxLines: null,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                hintText: 'What happened, and what did you expect?',
              ),
            ),
          ),
          Field(
            'Severity',
            DropdownButtonFormField<Severity>(
              isExpanded: true,
              validator: (v) => v == null ? 'Please fill this in' : null,
              items: [
                for (final s in Severity.values)
                  DropdownMenuItem(value: s, child: Text(s.label)),
              ],
              onChanged: (v) => _severity = v,
            ),
          ),
          Field(
            'Assigned to',
            PersonPicker(
              // A new project has other people, so the choice starts again.
              key: ValueKey(_projectId),
              store.assignableIn(_projectId),
              onChanged: (v) => _assigneeId = v,
            ),
          ),
          for (final i in similar)
            AppCard(
              highlight: true,
              title: 'This may have happened before',
              children: [
                CardRow(
                  i.title,
                  '${i.code} · ${formatDay(i.createdAt)} ${i.createdAt.year}'
                  '${i.resolution == null ? '' : '\nFix: ${i.resolution}'}',
                  pill: _statusPill(i),
                  onTap: () => _review(i),
                ),
                if (_reviewed.contains(i.id)) ...[
                  const SizedBox(height: 10),
                  GlassTabs(
                    labels: const ['Link as repeat', 'Different issue'],
                    index: switch (_repeat[i.id]) {
                      null => -1,
                      true => 0,
                      false => 1,
                    },
                    onChanged: (v) => setState(() {
                      // It can repeat only one earlier issue.
                      if (v == 0) _repeat.updateAll((_, _) => false);
                      _repeat[i.id] = v == 0;
                    }),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    "Your new issue stays separate. ${i.code} won't be changed.",
                    style: AppText.small,
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}
