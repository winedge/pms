import 'package:flutter/material.dart';

import '../data/client_store.dart';
import '../data/models.dart';
import '../data/session.dart';
import 'create.dart';
import 'login.dart';
import 'requests.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';

ClientStore _storeOf(BuildContext context) =>
    AppScope.of(context) as ClientStore;

/// The app for one client sign-in: view only, plus asking for a task.
class ClientApp extends StatefulWidget {
  const ClientApp(this.session, {super.key});
  final Session session;

  @override
  State<ClientApp> createState() => _ClientAppState();
}

class _ClientAppState extends State<ClientApp> {
  late final _store = ClientStore(widget.session)..refresh();
  late final _lifecycle = AppLifecycleListener(onResume: _store.refresh);
  final _page = ValueNotifier(AppPage.home);

  @override
  void initState() {
    super.initState();
    _lifecycle;
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    _store.dispose();
    _page.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _store,
    builder: (context, child) => _store.loaded
        ? child!
        : PmsMaterialApp(
            home: _store.problem == null
                ? const LoadingPage()
                : MessagePage(
                    _store.problem!,
                    action: 'Try again',
                    onPressed: _store.refresh,
                    onSignOut: widget.session.signOut,
                  ),
          ),
    child: AppScope(
      store: _store,
      page: _page,
      session: widget.session,
      child: const PmsMaterialApp(home: ClientHomePage()),
    ),
  );
}

class ClientHomePage extends StatefulWidget {
  const ClientHomePage({super.key});

  @override
  State<ClientHomePage> createState() => _ClientHomePageState();
}

class _ClientHomePageState extends State<ClientHomePage> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final store = _storeOf(context);
    return PageFrame(
      title: 'Your projects',
      autoRefresh: store.refresh,
      bottom: store.own.isEmpty
          ? null
          : GlassButton(
              'Request a task',
              onPressed: () => open(context, const NewRequestPage()),
            ),
      children: [
        GlassTabs(
          labels: const ['Projects', 'Requests'],
          index: _tab,
          onChanged: (i) => setState(() => _tab = i),
        ),
        if (_tab == 0) ...[
          if (store.own.isEmpty) const EmptyNote('No projects yet.'),
          for (final p in store.own)
            AppCard(
              key: ValueKey(p.id),
              title: p.name,
              onTap: () => open(context, ClientProjectPage(p.id)),
              children: [
                if (p.target != null)
                  Text('Target ${formatDay(p.target!)}', style: AppText.small),
                _Progress(p),
              ],
            ),
        ] else ...[
          if (store.requests.isEmpty)
            const EmptyNote('You have not requested any tasks yet.'),
          for (final r in store.requests) RequestCard(r, key: ValueKey(r.id)),
        ],
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.project);
  final ClientProject project;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const SizedBox(height: 12),
      ProgressLine(project.total == 0 ? 0 : project.done / project.total),
      const SizedBox(height: 6),
      Text(
        '${project.done} of ${project.total} tasks done',
        style: AppText.small,
      ),
    ],
  );
}

class ClientProjectPage extends StatefulWidget {
  const ClientProjectPage(this.id, {super.key});
  final String id;

  @override
  State<ClientProjectPage> createState() => _ClientProjectPageState();
}

class _ClientProjectPageState extends State<ClientProjectPage> {
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await AppScope.read(context).refreshProject(widget.id);
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final store = _storeOf(context);
    final p = store.own.where((p) => p.id == widget.id).firstOrNull;
    if (p == null) return const GonePage();
    return PageFrame(
      title: p.name,
      autoRefresh: () => store.refreshProject(p.id),
      bottom: GlassButton(
        'Request a task',
        onPressed: () => open(context, NewRequestPage(projectId: p.id)),
      ),
      children: [
        AppCard(
          title: 'Progress',
          children: [
            if (p.start != null || p.target != null)
              Text(
                [
                  if (p.start != null) 'Started ${formatDay(p.start!)}',
                  if (p.target != null) 'Target ${formatDay(p.target!)}',
                ].join(' · '),
                style: AppText.small,
              ),
            _Progress(p),
          ],
        ),
        if (p.milestones.isNotEmpty)
          AppCard(
            title: 'Milestones',
            children: [
              for (final m in p.milestones)
                CardRow(
                  m.title,
                  m.day == null ? '' : formatDay(m.day!),
                  pill: m.done
                      ? const Pill('Done', tone: AppColors.emerald)
                      : null,
                ),
            ],
          ),
        if (_loading && p.tasks.isEmpty && p.demos.isEmpty)
          const Padding(
            padding: EdgeInsets.all(32),
            child: Center(
              child: CircularProgressIndicator(semanticsLabel: 'Loading'),
            ),
          )
        else ...[
          AppCard(
            title: 'Tasks',
            children: [
              if (p.tasks.isEmpty) const EmptyNote('No tasks yet.'),
              for (final t in p.tasks)
                CardRow(
                  t.title,
                  [
                    t.code,
                    if (t.due != null) 'Due ${formatDay(t.due!)}',
                  ].join(' · '),
                  pill: Pill.status(t.status),
                  onTap: () => open(
                    context,
                    ClientRecordPage(RecordType.task, p.id, t.id),
                  ),
                ),
            ],
          ),
          AppCard(
            title: 'Demos',
            children: [
              if (p.demos.isEmpty) const EmptyNote('No demos yet.'),
              for (final d in p.demos)
                CardRow(
                  d.title,
                  formatDateTime(d.startsAt),
                  pill: Pill(d.status.label),
                  onTap: () => open(
                    context,
                    ClientRecordPage(RecordType.demo, p.id, d.id),
                  ),
                ),
            ],
          ),
        ],
      ],
    );
  }
}

/// One task or demo with the comments the team shared.
class ClientRecordPage extends StatefulWidget {
  const ClientRecordPage(this.type, this.projectId, this.id, {super.key});
  final RecordType type;
  final String projectId, id;

  @override
  State<ClientRecordPage> createState() => _ClientRecordPageState();
}

class _ClientRecordPageState extends State<ClientRecordPage> {
  @override
  void initState() {
    super.initState();
    (AppScope.read(context) as ClientStore).refreshComments(
      widget.type,
      widget.id,
    );
  }

  @override
  Widget build(BuildContext context) {
    final store = _storeOf(context);
    final p = store.own.where((p) => p.id == widget.projectId).firstOrNull;
    final task = p?.tasks.where((t) => t.id == widget.id).firstOrNull;
    final demo = p?.demos.where((d) => d.id == widget.id).firstOrNull;
    if (task == null && demo == null) return const GonePage();
    final comments = store.commentsFor(widget.id);
    return PageFrame(
      title: task?.code ?? demo!.code,
      autoRefresh: () async {
        await store.refreshProject(widget.projectId);
        await store.refreshComments(widget.type, widget.id);
      },
      children: [
        Text(task?.title ?? demo!.title, style: AppText.title),
        Facts({
          'Project': p!.name,
          'Status': task?.status.label ?? demo!.status.label,
          if (task?.due case final due?) 'Due': formatDay(due),
          if (demo != null)
            'When': '${formatDateTime(demo.startsAt)} (${demo.timeZone})',
        }),
        if (demo != null && demo.agenda.isNotEmpty)
          AppCard(
            title: 'Agenda',
            children: [for (final line in demo.agenda) CardRow(line, '')],
          ),
        if (demo?.clientNotes case final notes?)
          AppCard(title: 'Notes', children: [Text(notes)]),
        AppCard(
          title: 'Comments',
          children: [
            if (comments == null)
              const EmptyNote('Loading…')
            else if (comments.isEmpty)
              const EmptyNote('No comments yet.')
            else
              for (final c in comments)
                CardRow(c.text, '${c.author} · ${formatDateTime(c.at)}'),
          ],
        ),
      ],
    );
  }
}

class NewRequestPage extends StatefulWidget {
  const NewRequestPage({super.key, this.projectId});
  final String? projectId;

  @override
  State<NewRequestPage> createState() => _NewRequestPageState();
}

class _NewRequestPageState extends State<NewRequestPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _details = TextEditingController();
  late String? _projectId = widget.projectId;

  @override
  void dispose() {
    _title.dispose();
    _details.dispose();
    super.dispose();
  }

  Future<void> _send(ClientStore store) async {
    if (!_form.currentState!.validate()) return;
    final details = _details.text.trim();
    final sent = await attempt(
      context,
      () => store.askForTask(
        _projectId!,
        _title.text.trim(),
        details.isEmpty ? null : details,
      ),
    );
    if (!sent || !mounted) return;
    showNote(context, 'Request sent');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = _storeOf(context);
    return Form(
      key: _form,
      child: PageFrame(
        title: 'Request a task',
        bottom: GlassButton(
          'Send request',
          onPressed: store.busy ? null : () => _send(store),
        ),
        children: [
          Field(
            'Project',
            DropdownButtonFormField<String>(
              initialValue: _projectId,
              isExpanded: true,
              validator: notEmpty,
              items: [
                for (final p in store.own)
                  DropdownMenuItem(
                    value: p.id,
                    child: Text(p.name, overflow: TextOverflow.ellipsis),
                  ),
              ],
              onChanged: (v) => _projectId = v,
            ),
          ),
          textField('What do you need?', _title),
          textField('Details', _details, required: false, lines: 3),
          const EmptyNote(
            'The team looks at your request and approves or declines it. You '
            'can follow it under Requests.',
          ),
        ],
      ),
    );
  }
}
