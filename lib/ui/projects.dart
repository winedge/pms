import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'board.dart';
import 'clients.dart';
import 'create.dart';
import 'issues.dart';
import 'shell.dart';
import 'theme.dart';
import 'war_room.dart';
import 'widgets.dart';
import 'work.dart';

class ProjectsPage extends StatelessWidget {
  const ProjectsPage({super.key});

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return PageFrame(
      title: 'Projects',
      autoRefresh: store.refreshProjects,
      bottom: !store.canCreateProjects
          ? null
          : GlassButton(
              'New project',
              onPressed: () => open(context, const NewProjectPage()),
            ),
      children: [
        if (store.isAdmin)
          CardRow(
            'Project categories',
            store.categories.map((c) => c.name).join(', '),
            onTap: () => open(context, const CategoriesPage()),
          ),
        if (store.projects.isEmpty) const EmptyNote('No projects yet.'),
        for (final p in store.projects)
          AppCard(
            key: ValueKey(p.id),
            title: p.name,
            trailing: store.attention.any((t) => t.projectId == p.id)
                ? const Pill('Needs attention', tone: AppColors.amber)
                : const Pill('On track', tone: AppColors.emerald),
            onTap: () => open(context, ProjectPage(p.id)),
            children: [
              Text(
                [
                  store.clientName(p.clientId),
                  ?store.categoryName(p.categoryId),
                  'Owner ${store.nameOf(p.ownerId)}',
                ].join(' · '),
                style: AppText.small,
              ),
              _Progress(p),
            ],
          ),
      ],
    );
  }
}

class _Progress extends StatelessWidget {
  const _Progress(this.project);
  final Project project;

  @override
  Widget build(BuildContext context) {
    final tasks = AppScope.of(context).tasks.where(
      (t) => t.projectId == project.id && t.status != TaskStatus.cancelled,
    );
    final done = tasks.where((t) => t.status == TaskStatus.done).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 12),
        ProgressLine(tasks.isEmpty ? 0 : done / tasks.length),
        const SizedBox(height: 6),
        Text('$done of ${tasks.length} tasks done', style: AppText.small),
      ],
    );
  }
}

class ProjectPage extends StatefulWidget {
  const ProjectPage(this.id, {super.key});
  final String id;

  @override
  State<ProjectPage> createState() => _ProjectPageState();
}

class _ProjectPageState extends State<ProjectPage> {
  int _tab = 0;
  bool _board = false;

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final p = store.projects.where((p) => p.id == widget.id).firstOrNull;
    if (p == null) return const GonePage();
    final tasks = store.tasks.where((t) => t.projectId == p.id);
    final demos = store.demos.where((d) => d.projectId == p.id);
    final issues = store.issues.where((i) => i.projectId == p.id);
    final room = store.rooms.where((r) => r.id == p.id).firstOrNull;
    final tabs = GlassTabs(
      labels: [
        'Overview',
        'Tasks',
        'Demos',
        'Issues',
        if (room != null)
          room.unread == 0 ? 'War Room' : 'War Room (${room.unread})',
      ],
      index: _tab,
      onChanged: (i) => setState(() => _tab = i),
      trailing: _tab != 1
          ? null
          : ViewSwitch(
              board: _board,
              onChanged: (board) => setState(() => _board = board),
            ),
    );
    if (_tab == 4 && room != null) {
      return PageFrame(
        title: p.name,
        body: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            tabs,
            Expanded(child: RoomView(p.id)),
          ],
        ),
      );
    }
    return PageFrame(
      title: p.name,
      autoRefresh: () => store.refreshProject(p.id),
      bottom: switch (_tab) {
        1 when p.allows('contribute') => GlassButton(
          'New task',
          onPressed: () => open(context, NewTaskPage(projectId: p.id)),
        ),
        2 when p.canAddDemo => GlassButton(
          'New demo',
          onPressed: () => open(context, NewDemoPage(projectId: p.id)),
        ),
        3 when p.allows('contribute') => GlassButton(
          'New issue',
          onPressed: () => open(context, const NewIssuePage()),
        ),
        _ => null,
      },
      children: [
        tabs,
        ...switch (_tab) {
          0 => [
            Facts({
              'Client': store.clientName(p.clientId),
              'Category': store.categoryName(p.categoryId) ?? 'None',
              'Owner': store.nameOf(p.ownerId),
              if (p.product != null) 'Product': p.product!,
              if (p.outcome != null) 'Outcome': p.outcome!,
            }),
            if (p.allows('edit') || p.allows('assignClient'))
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () => showModalBottomSheet<void>(
                    context: context,
                    isScrollControlled: true,
                    builder: (_) => _EditProjectSheet(p),
                  ),
                  child: Text(
                    p.allows('assignClient')
                        ? 'Change client or category'
                        : 'Change category',
                  ),
                ),
              ),
            AppCard(title: 'Progress', children: [_Progress(p)]),
          ],
          1 => [
            if (_board)
              TaskBoard(tasks)
            else ...[
              if (tasks.isEmpty) const EmptyNote('No tasks yet.'),
              for (final t in tasks) TaskCard(t),
            ],
          ],
          2 => [
            if (demos.isEmpty) const EmptyNote('No client demos yet.'),
            for (final d in demos) DemoCard(d),
          ],
          _ => [
            if (issues.isEmpty) const EmptyNote('No issues for this project.'),
            for (final i in issues) IssueCard(i),
          ],
        },
      ],
    );
  }
}

class _EditProjectSheet extends StatefulWidget {
  const _EditProjectSheet(this.project);
  final Project project;

  @override
  State<_EditProjectSheet> createState() => _EditProjectSheetState();
}

class _EditProjectSheetState extends State<_EditProjectSheet> {
  late String? _clientId = widget.project.clientId;
  late String? _categoryId = widget.project.categoryId;
  List<Client>? _clients;
  List<Category>? _categories;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Kept while the sheet is open, so a refresh can't take away the choice.
    final store = AppScope.of(context);
    _clients ??= [...store.clients];
    _categories ??= [...store.categories];
  }

  Future<void> _save(PmsStore store) async {
    final saved = await attempt(
      context,
      () => store.editProject(
        widget.project,
        categoryId: _categoryId,
        clientId: _clientId,
      ),
    );
    if (saved && mounted) Navigator.pop(context);
  }

  Widget _picker(
    String? value,
    String none,
    Iterable<(String, String)> options,
    ValueChanged<String?> onChanged,
  ) => DropdownButtonFormField<String?>(
    initialValue: options.any((o) => o.$1 == value) ? value : null,
    isExpanded: true,
    items: [
      DropdownMenuItem(child: Text(none)),
      for (final (id, name) in options)
        DropdownMenuItem(
          value: id,
          child: Text(name, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: (v) => setState(() => onChanged(v)),
  );

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final p = widget.project;
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(p.name, style: AppText.title),
            if (p.allows('assignClient')) ...[
              Field(
                'Client',
                _picker(
                  _clientId,
                  'Internal project, no client',
                  _clients!.map((c) => (c.id, c.name)),
                  (v) => _clientId = v,
                ),
              ),
              if (_clientId != p.clientId)
                const EmptyNote(
                  'Its tasks and issues move to the new client. Demos that '
                  'are already planned keep their client.',
                ),
            ],
            if (p.allows('edit'))
              Field(
                'Category',
                _picker(
                  _categoryId,
                  'No category',
                  _categories!.map((c) => (c.id, c.name)),
                  (v) => _categoryId = v,
                ),
              ),
            const SizedBox(height: 12),
            GlassButton(
              'Save project',
              onPressed:
                  store.busy ||
                      (_clientId == p.clientId && _categoryId == p.categoryId)
                  ? null
                  : () => _save(store),
            ),
          ],
        ),
      ),
    );
  }
}

/// Where admins add, rename and remove the project categories.
class CategoriesPage extends StatelessWidget {
  const CategoriesPage({super.key});

  Future<String?> _askName(
    BuildContext context,
    String title, [
    String initial = '',
  ]) async => (await askText(
    context,
    title: title,
    questions: const ['Category name'],
    initial: initial,
    maxLength: 60,
  ))?.single;

  Future<void> _add(BuildContext context, PmsStore store) async {
    final name = await _askName(context, 'New category');
    if (name == null || !context.mounted) return;
    await attempt(context, () => store.addCategory(name));
  }

  Future<void> _rename(BuildContext context, PmsStore store, Category c) async {
    final name = await _askName(context, 'Rename category', c.name);
    if (name == null || name == c.name || !context.mounted) return;
    await attempt(context, () => store.renameCategory(c, name));
  }

  Future<void> _remove(BuildContext context, PmsStore store, Category c) async {
    final yes = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Remove ${c.name}?'),
        content: Text(switch (c.projectCount) {
          0 => 'No projects use it.',
          1 => '1 project uses it. It stays, without a category.',
          final n => '$n projects use it. They stay, without a category.',
        }),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!(yes ?? false) || !context.mounted) return;
    await attempt(context, () => store.removeCategory(c));
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return PageFrame(
      title: 'Project categories',
      bottom: GlassButton(
        'New category',
        onPressed: store.busy ? null : () => _add(context, store),
      ),
      children: [
        if (store.categories.isEmpty)
          const EmptyNote('No categories yet. Add the first one below.'),
        for (final c in store.categories)
          AppCard(
            key: ValueKey(c.id),
            title: c.name,
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Rename ${c.name}',
                  icon: const Icon(Icons.edit_outlined, size: 20),
                  onPressed: store.busy
                      ? null
                      : () => _rename(context, store, c),
                ),
                IconButton(
                  tooltip: 'Remove ${c.name}',
                  icon: const Icon(Icons.delete_outline, size: 20),
                  onPressed: store.busy
                      ? null
                      : () => _remove(context, store, c),
                ),
              ],
            ),
            children: [
              Text(
                c.projectCount == 1
                    ? '1 project'
                    : '${c.projectCount} projects',
                style: AppText.small,
              ),
            ],
          ),
      ],
    );
  }
}
