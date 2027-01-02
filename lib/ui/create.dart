import 'package:flutter/material.dart';

import '../data/models.dart';
import '../data/store.dart';
import 'clients.dart';
import 'projects.dart';
import 'shell.dart';
import 'theme.dart';
import 'widgets.dart';
import 'work.dart';

/// A labelled text box for a form.
Widget textField(
  String label,
  TextEditingController controller, {
  bool required = true,
  int lines = 1,
  String? hint,
  TextInputType? keyboard,
  String? Function(String?)? check,
}) => Field(
  required ? label : '$label (optional)',
  TextFormField(
    controller: controller,
    validator: check ?? (required ? notEmpty : null),
    keyboardType: keyboard,
    minLines: lines,
    maxLines: lines == 1 ? 1 : null,
    textCapitalization: TextCapitalization.sentences,
    decoration: InputDecoration(hintText: hint),
  ),
);

String? _orNull(TextEditingController c) =>
    c.text.trim().isEmpty ? null : c.text.trim();

/// One entry per line, without the empty ones.
List<String> _lines(TextEditingController c) => [
  for (final line in c.text.split('\n'))
    if (line.trim().isNotEmpty) line.trim(),
];

/// Saves with [create], then shows the new record's page in place of the form.
Future<void> _finish<T extends Entity>(
  BuildContext context,
  GlobalKey<FormState> form,
  Future<T> Function() create,
  Widget Function(T) page,
) async {
  if (!form.currentState!.validate()) return;
  T? made;
  final saved = await attempt(context, () async => made = await create());
  if (!saved || !context.mounted) return;
  showNote(context, '${made!.code} created');
  await Navigator.of(context)
      .pushReplacement(MaterialPageRoute<void>(builder: (_) => page(made!)));
}

class _ProjectPicker extends StatelessWidget {
  const _ProjectPicker(this.value, {required this.onChanged, this.test});
  final String? value;
  final ValueChanged<String?> onChanged;
  final bool Function(Project)? test;

  @override
  Widget build(BuildContext context) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    validator: notEmpty,
    items: [
      for (final p in AppScope.of(context).projects)
        if (p.allows('contribute') && (test?.call(p) ?? true))
          DropdownMenuItem(
            value: p.id,
            child: Text(p.name, overflow: TextOverflow.ellipsis),
          ),
    ],
    onChanged: onChanged,
  );
}

class NewTaskPage extends StatefulWidget {
  const NewTaskPage({super.key, this.projectId, this.title});
  final String? projectId, title;

  @override
  State<NewTaskPage> createState() => _NewTaskPageState();
}

class _NewTaskPageState extends State<NewTaskPage> {
  final _form = GlobalKey<FormState>();
  late final _title = TextEditingController(text: widget.title);
  final _next = TextEditingController();
  late String? _projectId = widget.projectId;
  var _ownerIds = <String>[];
  DateTime? _start;
  int? _days;
  final _after = <String>{};

  @override
  void dispose() {
    _title.dispose();
    _next.dispose();
    super.dispose();
  }

  Future<void> _save(PmsStore store) => _finish(
    context,
    _form,
    () => store.createTask(
      title: _title.text.trim(),
      projectId: _projectId!,
      ownerIds: _ownerIds,
      nextAction: _orNull(_next),
      start: _start,
      durationDays: _days,
      dependsOn: _after.toList(),
    ),
    (t) => TaskPage(t.id),
  );

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    final earlier = store.openTasks
        .where((t) => t.projectId == _projectId)
        .toList();
    return Form(
      key: _form,
      child: PageFrame(
        title: 'New task',
        bottom: GlassButton(
          'Create task',
          onPressed: store.busy ? null : () => _save(store),
        ),
        children: [
          textField('Title', _title),
          Field(
            'Project',
            _ProjectPicker(
              _projectId,
              onChanged: (v) => setState(() {
                _projectId = v;
                _ownerIds = [];
                _after.clear();
              }),
            ),
          ),
          Field(
            'Owners (optional)',
            PeoplePicker(
              key: ValueKey(_projectId),
              store.assignableIn(_projectId),
              required: false,
              onChanged: (v) => _ownerIds = v,
            ),
          ),
          textField(
            'Next action',
            _next,
            required: false,
            hint: 'The first thing to do',
          ),
          Field(
            'Start date (optional)',
            DayField(
              store.today,
              required: false,
              onChanged: (v) => _start = v,
            ),
          ),
          Field(
            'Working days (optional)',
            DaysPicker(required: false, onChanged: (v) => _days = v),
          ),
          if (earlier.isNotEmpty)
            Field(
              'Waits for (optional)',
              Wrap(
                spacing: 8,
                children: [
                  for (final t in earlier)
                    FilterChip(
                      label: Text('${t.code} · ${t.title}'),
                      selected: _after.contains(t.id),
                      onSelected: (on) => setState(
                        () => on ? _after.add(t.id) : _after.remove(t.id),
                      ),
                    ),
                ],
              ),
            ),
          const EmptyNote(
            'It starts as a draft. The due date is worked out from the start '
            'date, the working days and the tasks it waits for.',
          ),
        ],
      ),
    );
  }
}

class NewProjectPage extends StatefulWidget {
  const NewProjectPage({super.key});

  @override
  State<NewProjectPage> createState() => _NewProjectPageState();
}

class _NewProjectPageState extends State<NewProjectPage> {
  static const _internal = '';
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _outcome = TextEditingController();
  Future<List<Person>>? _leads;
  String? _clientId, _leadId, _categoryId;
  DateTime? _start, _target;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _leads ??= AppScope.of(context).possibleLeads();
  }

  @override
  void dispose() {
    _name.dispose();
    _outcome.dispose();
    super.dispose();
  }

  Future<void> _save(PmsStore store) => _finish(
    context,
    _form,
    () => store.createProject(
      name: _name.text.trim(),
      outcome: _outcome.text.trim(),
      clientId: _clientId == _internal ? null : _clientId,
      leadId: _leadId!,
      categoryId: _categoryId,
      start: _start,
      target: _target,
    ),
    (p) => ProjectPage(p.id),
  );

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return Form(
      key: _form,
      child: PageFrame(
        title: 'New project',
        bottom: GlassButton(
          'Create project',
          onPressed: store.busy ? null : () => _save(store),
        ),
        children: [
          textField('Name', _name),
          textField(
            'Outcome',
            _outcome,
            lines: 2,
            hint: 'What will be true when it is done?',
          ),
          Field(
            'Client',
            DropdownButtonFormField<String>(
              isExpanded: true,
              validator: (v) => v == null ? 'Please fill this in' : null,
              items: [
                const DropdownMenuItem(
                  value: _internal,
                  child: Text('Internal project, no client'),
                ),
                for (final c in store.clients)
                  DropdownMenuItem(value: c.id, child: Text(c.name)),
              ],
              onChanged: (v) => _clientId = v,
            ),
          ),
          if (store.categories.isNotEmpty)
            Field(
              'Category (optional)',
              DropdownButtonFormField<String?>(
                isExpanded: true,
                items: [
                  const DropdownMenuItem(child: Text('No category')),
                  for (final c in store.categories)
                    DropdownMenuItem(value: c.id, child: Text(c.name)),
                ],
                onChanged: (v) => _categoryId = v,
              ),
            ),
          Field(
            'Lead',
            FutureBuilder(
              future: _leads,
              builder: (context, found) => found.hasError
                  ? const Text(
                      "The list of leads couldn't be loaded. Go back and try again.",
                    )
                  : PersonPicker(
                      found.data ?? const [],
                      onChanged: (v) => _leadId = v,
                    ),
            ),
          ),
          Field(
            'Start date (optional)',
            DayField(
              store.today,
              required: false,
              onChanged: (v) => _start = v,
            ),
          ),
          Field(
            'Target date (optional)',
            DayField(
              store.today,
              required: false,
              onChanged: (v) => _target = v,
            ),
          ),
        ],
      ),
    );
  }
}

class NewDemoPage extends StatefulWidget {
  const NewDemoPage({super.key, this.projectId});
  final String? projectId;

  @override
  State<NewDemoPage> createState() => _NewDemoPageState();
}

class _NewDemoPageState extends State<NewDemoPage> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _agenda = TextEditingController();
  final _clientPeople = TextEditingController();
  final _teamPeople = TextEditingController();
  final _checklist = TextEditingController();
  final _clientNotes = TextEditingController();
  final _internalNotes = TextEditingController();
  late String? _projectId = widget.projectId;
  String? _ownerId;
  DateTime? _startsAt;
  int _minutes = 45;
  bool _held = false;

  @override
  void dispose() {
    for (final c in [
      _title,
      _agenda,
      _clientPeople,
      _teamPeople,
      _checklist,
      _clientNotes,
      _internalNotes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(PmsStore store) => _finish(
    context,
    _form,
    () => store.createDemo(
      title: _title.text.trim(),
      projectId: _projectId!,
      ownerId: _ownerId!,
      startsAt: _startsAt!,
      minutes: _minutes,
      agenda: _lines(_agenda),
      clientPeople: _lines(_clientPeople),
      teamPeople: _lines(_teamPeople),
      checklist: _lines(_checklist),
      clientNotes: _orNull(_clientNotes),
      internalNotes: _orNull(_internalNotes),
      alreadyHeld: _held,
    ),
    (d) => DemoPage(d.id),
  );

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return Form(
      key: _form,
      child: PageFrame(
        title: 'New demo',
        bottom: GlassButton(
          'Create demo',
          onPressed: store.busy ? null : () => _save(store),
        ),
        children: [
          if (store.isAdmin)
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('This demo already took place'),
              subtitle: const Text(
                'Save it, then record what happened on its page.',
                style: AppText.small,
              ),
              value: _held,
              onChanged: (v) => setState(() {
                _held = v;
                _startsAt = null;
              }),
            ),
          textField('Title', _title),
          Field(
            'Project',
            _ProjectPicker(
              _projectId,
              test: (p) => p.canAddDemo,
              onChanged: (v) => setState(() {
                _projectId = v;
                _ownerId = null;
              }),
            ),
          ),
          Field(
            'Owner',
            PersonPicker(
              key: ValueKey(_projectId),
              store.membersOf(_projectId),
              onChanged: (v) => _ownerId = v,
            ),
          ),
          Field(
            '${_held ? 'Started' : 'Starts'} (${store.timeZone})',
            DayField(
              key: ValueKey(_held),
              store.today,
              withTime: true,
              after: _held ? null : store.now,
              before: _held ? store.now : null,
              onChanged: (v) => _startsAt = v,
            ),
          ),
          Field(
            'Length',
            DropdownButtonFormField<int>(
              initialValue: _minutes,
              isExpanded: true,
              items: [
                for (final n in const [15, 30, 45, 60, 90, 120])
                  DropdownMenuItem(value: n, child: Text('$n minutes')),
              ],
              onChanged: (v) => _minutes = v!,
            ),
          ),
          textField('Agenda', _agenda, lines: 3, hint: 'One item per line'),
          textField(
            'Client attendees',
            _clientPeople,
            lines: 2,
            hint: 'One name per line',
          ),
          textField(
            'Team attendees',
            _teamPeople,
            required: false,
            lines: 2,
            hint: 'One name per line',
          ),
          textField(
            'Environment checklist',
            _checklist,
            required: false,
            lines: 2,
            hint: 'One item per line',
          ),
          textField('Client notes', _clientNotes, required: false, lines: 2),
          textField(
            'Internal notes',
            _internalNotes,
            required: false,
            lines: 2,
            hint: 'Only your team can see this',
          ),
        ],
      ),
    );
  }
}

/// Changes what a demo is about. Its time moves with "Reschedule" instead.
class EditClientPage extends StatefulWidget {
  /// Keeps the client as it was when the form opened, like [EditDemoPage].
  const EditClientPage(this.client, {super.key});
  final Client client;

  @override
  State<EditClientPage> createState() => _EditClientPageState();
}

class _EditClientPageState extends State<EditClientPage> {
  final _form = GlobalKey<FormState>();
  late final _client = widget.client;
  late final _name = TextEditingController(text: _client.name);
  late final _contact = TextEditingController(text: _client.contactName);
  late final _phone = TextEditingController(text: _client.contactPhone);

  /// The same rule as the server's.
  static final _number = RegExp(r'^\+?\d[\d ().-]{5,}$');

  @override
  void dispose() {
    _name.dispose();
    _contact.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save(PmsStore store) async {
    if (!_form.currentState!.validate()) return;
    final saved = await attempt(
      context,
      () => store.editClient(
        _client,
        name: _name.text.trim(),
        contactName: _orNull(_contact),
        contactPhone: _orNull(_phone),
      ),
    );
    if (!saved || !mounted) return;
    showNote(context, '${_name.text.trim()} saved');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return Form(
      key: _form,
      child: PageFrame(
        title: 'Edit client',
        bottom: GlassButton(
          'Save changes',
          onPressed: store.busy ? null : () => _save(store),
        ),
        children: [
          textField('Client name', _name),
          textField('Contact person', _contact, required: false),
          textField(
            'Contact phone',
            _phone,
            required: false,
            hint: 'With the country code',
            keyboard: TextInputType.phone,
            check: (v) =>
                v!.trim().isEmpty ||
                    v.trim().length <= 30 && _number.hasMatch(v.trim())
                ? null
                : 'Use a phone number, for example +91 98765 43210',
          ),
        ],
      ),
    );
  }
}

class EditDemoPage extends StatefulWidget {
  /// Keeps the demo as it was when the form opened, so the server refuses to
  /// overwrite what someone else changed since.
  const EditDemoPage(this.demo, {super.key});
  final Demo demo;

  @override
  State<EditDemoPage> createState() => _EditDemoPageState();
}

class _EditDemoPageState extends State<EditDemoPage> {
  final _form = GlobalKey<FormState>();
  late final _demo = widget.demo;
  late final _agenda = TextEditingController(text: _demo.agenda.join('\n'));
  late final _clientPeople = TextEditingController(text: _names(client: true));
  late final _teamPeople = TextEditingController(text: _names(client: false));
  late final _clientNotes = TextEditingController(text: _demo.clientNotes);
  late final _internalNotes = TextEditingController(text: _demo.internalNotes);

  String _names({required bool client}) => _demo.attendees
      .where((a) => a.client == client)
      .map((a) => a.name)
      .join('\n');

  /// People whose name stays keep their role and attendance.
  List<Attendee> _people(TextEditingController names, {required bool client}) {
    final known = _demo.attendees.where((a) => a.client == client).toList();
    return [
      for (final name in _lines(names))
        switch (known.indexWhere((a) => a.name == name)) {
          -1 => Attendee(name, client: client),
          final at => known.removeAt(at),
        },
    ];
  }

  @override
  void dispose() {
    for (final c in [
      _agenda,
      _clientPeople,
      _teamPeople,
      _clientNotes,
      _internalNotes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save(PmsStore store) async {
    if (!_form.currentState!.validate()) return;
    final open = _demo.isScheduled;
    final saved = await attempt(
      context,
      () => store.editDemo(
        _demo,
        agenda: open ? _lines(_agenda) : _demo.agenda,
        attendees: open
            ? [
                ..._people(_clientPeople, client: true),
                ..._people(_teamPeople, client: false),
              ]
            : _demo.attendees,
        clientNotes: _orNull(_clientNotes),
        internalNotes: _orNull(_internalNotes),
      ),
    );
    if (!saved || !mounted) return;
    showNote(context, '${_demo.code} saved');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final store = AppScope.of(context);
    return Form(
      key: _form,
      child: PageFrame(
        title: 'Edit ${_demo.code}',
        bottom: GlassButton(
          'Save changes',
          onPressed: store.busy ? null : () => _save(store),
        ),
        children: [
          if (_demo.isScheduled) ...[
            textField('Agenda', _agenda, lines: 3, hint: 'One item per line'),
            textField(
              'Client attendees',
              _clientPeople,
              required: false,
              lines: 2,
              hint: 'One name per line',
            ),
            textField(
              'Team attendees',
              _teamPeople,
              required: false,
              lines: 2,
              hint: 'One name per line',
            ),
          ],
          textField('Client notes', _clientNotes, required: false, lines: 2),
          textField(
            'Internal notes',
            _internalNotes,
            required: false,
            lines: 2,
            hint: 'Only your team can see this',
          ),
        ],
      ),
    );
  }
}
