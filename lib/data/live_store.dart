import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;
import 'package:timezone/data/latest_all.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import '../api/client.dart';
import 'models.dart';
import 'session.dart';
import 'store.dart';

/// The signed-in person's records on the server. It belongs to one sign-in and
/// is thrown away at sign-out, so nothing carries over to the next person.
///
/// Server times are shown in the workspace's time zone. Actions throw an
/// [ApiException] with a message for the user when they fail.
class LiveStore extends PmsStore {
  LiveStore(this._session, {super.clock}) : super.empty() {
    zones.initializeTimeZones();
  }

  final Session _session;
  ApiClient get _api => _session.api;

  late tz.Location _zone;
  bool loaded = false, _busy = false, _disposed = false;
  String? _problem;
  int _refreshes = 0;
  final _people = <String, Json>{};
  final _members = <String, List<Person>>{};
  final _open = <(RecordType, String)>[];

  @override
  bool get live => true;
  @override
  bool get busy => _busy;
  @override
  String? get problem => _problem;

  @override
  DateTime get now => _wall(clock().toUtc().toIso8601String());
  @override
  DateTime get today {
    final n = now;
    return DateTime(n.year, n.month, n.day);
  }

  // Loading

  /// Reloads everything this person may see. A failure keeps the old records
  /// and sets [problem].
  // shortcut: loads every record, which is fine for a few thousand; use the
  // list filters and pages per screen when a workspace outgrows that.
  @override
  Future<void> refresh() async {
    final run = ++_refreshes;
    bool outdated() => _disposed || run != _refreshes;
    try {
      final [
        me,
        clients,
        categories,
        projects,
        tasks,
        issues,
        demos,
        due,
        dismissed,
        asked,
        rooms,
      ] = await Future.wait([
        _api.request('GET', '/me'),
        _api.request('GET', '/clients').then(_items),
        _api.request('GET', '/categories').then(_items),
        _all('/projects'),
        _all('/tasks'),
        _all('/issues'),
        _all('/demos'),
        _api.request('GET', '/reminders').then(_items),
        _api.request('GET', '/reminders?status=dismissed').then(_items),
        // Only admins may read them.
        _session.me?.role == 'admin'
            ? _all('/task-requests')
            : Future.value([]),
        _loadRooms(),
      ]);
      if (outdated()) return;
      final workspace = me['workspace'];
      _zone = tz.getLocation(workspace['timeZone']);
      _people[me['id']] = me;
      final openComments = comments;
      final openUpdates = updates;
      read({
        'today': workspace['today'],
        'timeZone': workspace['timeZone'],
        'workspace': {
          'name': workspace['name'],
          'monogram': initialsOf(workspace['name']),
        },
        'currentUserId': me['id'],
        'clients': clients,
        'categories': categories,
        'rooms': [for (final r in rooms) _roomJson(r)],
        'requests': [for (final r in asked) _request(r)],
        'projects': [for (final p in projects) _project(p)],
        'tasks': [for (final t in tasks) _task(t)],
        'demos': [for (final d in demos) _demo(d)],
        'issues': [for (final i in issues) _issue(i)],
        // Last, because the records above add their people.
        'people': _people.values.toList(),
      });
      updates = openUpdates;
      comments = openComments;
      reminders = [
        for (final r in [...due, ...dismissed]) _reminder(r),
      ];
      loaded = true;
      _problem = null;
      for (final (type, id) in {..._open}) {
        unawaited(_loadDetails(type, id));
      }
      // The old lists stay until the new ones arrive: a form may be using them.
      for (final id in [..._members.keys]) {
        unawaited(_loadMembers(id));
      }
    } catch (e, stack) {
      if (outdated()) return;
      _fail(e, stack);
    }
    notifyListeners();
  }

  /// Loads a part and shows it, unless a save or a full reload started in the
  /// meantime. A record that is gone needs the full reload.
  Future<void> _refreshPart<T>(
    Future<T> Function() load,
    void Function(T) show,
  ) async {
    final run = _refreshes;
    bool outdated() => _disposed || run != _refreshes;
    try {
      final reply = await load();
      if (outdated()) return;
      show(reply);
      _refreshPeople();
      _problem = null;
    } on ApiException catch (e, stack) {
      if (outdated()) return;
      if (e.code == 'NOT_FOUND' || e.code == 'FORBIDDEN') return refresh();
      _fail(e, stack);
    } catch (e, stack) {
      if (outdated()) return;
      _fail(e, stack);
    }
    notifyListeners();
  }

  @override
  Future<void> refreshTasks() => _refreshPart(
    () => _all('/tasks'),
    (found) => tasks = [for (final t in found) Task.fromJson(_task(t))],
  );

  @override
  Future<void> refreshProjects() => _refreshPart(
    () => Future.wait([_all('/projects'), _all('/tasks')]),
    (found) {
      projects = [for (final p in found[0]) Project.fromJson(_project(p))];
      tasks = [for (final t in found[1]) Task.fromJson(_task(t))];
    },
  );

  @override
  Future<void> refreshProject(String id) => _refreshPart(
    () => Future.wait([
      _api.request('GET', '/projects/$id').then((p) => [p]),
      _all('/tasks?projectId=$id'),
      _all('/demos?projectId=$id'),
      _all('/issues?projectId=$id'),
    ]),
    (found) {
      _put(projects, Project.fromJson(_project(found[0].single)));
      tasks = [
        ...tasks.where((t) => t.projectId != id),
        for (final t in found[1]) Task.fromJson(_task(t)),
      ];
      demos = [
        ...demos.where((d) => d.projectId != id),
        for (final d in found[2]) Demo.fromJson(_demo(d)),
      ];
      issues = [
        ...issues.where((i) => i.projectId != id),
        for (final i in found[3]) Issue.fromJson(_issue(i)),
      ];
    },
  );

  @override
  Future<void> refreshTimeline() => _refreshPart(
    () => Future.wait([_all('/tasks'), _all('/demos')]),
    (found) {
      tasks = [for (final t in found[0]) Task.fromJson(_task(t))];
      demos = [for (final d in found[1]) Demo.fromJson(_demo(d))];
    },
  );

  @override
  Future<void> refreshRecord(RecordType type, String id) async {
    await _refreshPart(
      () => _api.request('GET', '/${type.name}s/$id'),
      switch (type) {
        RecordType.task => _putTask,
        RecordType.issue => _putIssue,
        RecordType.demo => _putDemo,
        RecordType.request => _putRequest,
        RecordType.room => (_) {},
      },
    );
    if (!_disposed && _find(type, id) != null) await _loadDetails(type, id);
  }

  void _fail(Object e, StackTrace stack) {
    if (e is ApiException) {
      // A record that is gone disappears with the next reload.
      if (e.code != 'NOT_FOUND' && !_session.ended(e)) _problem = e.message;
    } else {
      // The error itself can quote the reply.
      debugPrint('A reply could not be read: ${e.runtimeType}\n$stack');
      _problem = "Something went wrong and the data couldn't be loaded.";
    }
  }

  static List _items(dynamic reply) => reply['items'];

  Future<List> _all(String path) async {
    final items = [];
    final join = path.contains('?') ? '&' : '?';
    String? cursor;
    do {
      final next = cursor == null
          ? ''
          : '&cursor=${Uri.encodeQueryComponent(cursor)}';
      final page = await _api.request('GET', '$path${join}limit=100$next');
      items.addAll(page['items']);
      cursor = page['nextCursor'];
    } while (cursor != null);
    return items;
  }

  @override
  void openRecord(RecordType type, String id) {
    _open.add((type, id));
    unawaited(_loadDetails(type, id));
  }

  @override
  void closeRecord(RecordType type, String id) => _open.remove((type, id));

  Future<void> _loadDetails(RecordType type, String id) async {
    final target = '?targetType=${type.name}&targetId=$id';
    final record = _find(type, id);
    // The files and hours of a finished task stay readable.
    final canEdit = record is Task
        ? canContribute(record.projectId)
        : record?.allows('edit') ?? false;
    try {
      final [history, files, extra, remarks, hours] = await Future.wait([
        _all('/activity$target'),
        // People who can only read may not list files.
        canEdit
            ? _api.request('GET', '/files$target').then(_items)
            : Future.value([]),
        switch (type) {
          RecordType.task => _all('/daily-updates?taskId=$id'),
          _ => Future.value([]),
        },
        _all('/comments$target'),
        canEdit && type != RecordType.demo
            ? _all('/effort-logs$target')
            : Future.value([]),
      ]);
      if (_disposed) return;
      activity = [
        ...activity.where((a) => a.recordId != id),
        for (final a in history)
          Activity(id, _activityText(a), _who(a['actor']), _wall(a['at'])),
      ];
      attachments = [
        ...attachments.where((a) => a.recordId != id),
        for (final f in files) _attachment(f),
      ];
      if (type == RecordType.task) {
        updates = [
          ...updates.where((u) => u.taskId != id),
          for (final u in extra) _update(u),
        ];
      }
      comments[id] = [for (final c in remarks) _comment(c)];
      effort[id] = [for (final e in hours) _effort(e)];
      _refreshPeople();
    } catch (e, stack) {
      if (_disposed) return;
      _fail(e, stack);
    }
    notifyListeners();
  }

  Entity? _find(RecordType type, String id) => switch (type) {
    RecordType.task => tasks,
    RecordType.issue => issues,
    RecordType.demo => demos,
    RecordType.request => requests,
    RecordType.room => const <Entity>[],
  }.where((e) => e.id == id).firstOrNull;

  @override
  List<Person> membersOf(String? projectId) {
    if (projectId == null) return const [];
    if (_members[projectId] case final known?) return known;
    unawaited(_loadMembers(projectId));
    return _members[projectId] = const [];
  }

  Future<void> _loadMembers(String projectId) async {
    try {
      final reply = await _api.request('GET', '/projects/$projectId/members');
      _members[projectId] = [
        for (final p in reply['items'])
          if (p['role'] != 'readonly') Person.fromJson(p),
      ];
    } catch (e, stack) {
      if (_disposed) return;
      _fail(e, stack);
    }
    notifyListeners();
  }

  // War Rooms. They don't use [_save]: a message changes no other record, so
  // nothing needs to be reloaded.

  @override
  bool get warRooms => _session.me?.warRooms ?? false;

  Future<dynamic> _room(String method, String path, [Object? body]) async {
    try {
      return await _api.request(method, path, body);
    } on ApiException catch (e) {
      _session.ended(e);
      rethrow;
    }
  }

  Json _roomJson(dynamic r) => {
    ...r,
    if (r['lastMessage'] case final last?)
      'lastMessage': {...last, 'createdAt': _wallText(last['createdAt'])},
  };

  /// As sent: the first load only knows the time zone afterwards.
  Future<List> _loadRooms() async =>
      warRooms ? _items(await _api.request('GET', '/war-rooms')) : [];

  @override
  Future<void> refreshRooms() => _refreshPart(
    _loadRooms,
    (found) => rooms = [for (final r in found) Room.fromJson(_roomJson(r))],
  );

  @override
  Future<Room> loadRoom(String id) async =>
      Room.fromJson(_roomJson(await _room('GET', '/projects/$id/war-room')));

  @override
  Future<(List<RoomMessage>, bool)> roomMessages(
    String id, {
    int? before,
    int? after,
  }) async {
    final reply = await _room(
      'GET',
      '/projects/$id/messages?limit=50'
          '${before == null ? '' : '&before=$before'}'
          '${after == null ? '' : '&after=$after'}',
    );
    return (
      [
        for (final m in reply['items'])
          RoomMessage.fromJson({...m, 'createdAt': _wallText(m['createdAt'])}),
      ],
      reply['more'] as bool,
    );
  }

  @override
  Future<void> sendToRoom(String id, String text, List<String> mentionIds) =>
      _room('POST', '/projects/$id/messages', {
        'text': text,
        'mentionIds': mentionIds,
      });

  @override
  Future<void> markRoomRead(String id, int number) async {
    await _room('PUT', '/projects/$id/war-room/read', {'number': number});
    await super.markRoomRead(id, number);
  }

  // Reading replies

  DateTime _wall(String instant) {
    final t = tz.TZDateTime.from(DateTime.parse(instant), _zone);
    return DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second);
  }

  String? _wallText(String? instant) =>
      instant == null ? null : _wall(instant).toIso8601String();

  String _instant(DateTime wall) => tz.TZDateTime(
    _zone,
    wall.year,
    wall.month,
    wall.day,
    wall.hour,
    wall.minute,
  ).toUtc().toIso8601String();

  static String _date(DateTime d) => d.toIso8601String().substring(0, 10);

  /// Remembers a `{ id, name }` from a reply, so its name can be shown.
  String? _who(dynamic person) {
    if (person == null) return null;
    _people[person['id']] = {...?_people[person['id']], ...person};
    return person['id'];
  }

  void _refreshPeople() =>
      people = [for (final p in _people.values) Person.fromJson(p)];

  Json _request(dynamic r) => {...r, 'createdAt': _wallText(r['createdAt'])};

  Json _project(dynamic p) => {...p, 'ownerId': _who(p['lead'])};

  Json _task(dynamic t) {
    return {
      ...t,
      'ownerIds': [
        for (final p in t['owners'] ?? [?t['owner']]) ?_who(p),
      ],
      'start': t['startDate'],
    };
  }

  Json _demo(dynamic d) {
    _who(d['owner']);
    for (final x in d['decisions']) {
      _who(x['owner']);
    }
    return {
      ...d,
      'startsAt': _wallText(d['startsAt']),
      'timeZone': _zone.name,
      'outcome': d['minutes'],
      'reason': d['whoMissed'] ?? d['reason'],
    };
  }

  Json _issue(dynamic i) {
    _who(i['assignee']);
    return {
      ...i,
      'creatorId': _who(i['reporter']),
      'contributorIds': [for (final p in i['contributors']) ?_who(p)],
      'createdAt': _wallText(i['createdAt']),
      'resolvedAt': _wallText(i['resolvedAt']),
      'resolutionVerified': i['verified'],
      'verifiedById': _who(i['verifiedBy']),
      'verifiedAt': _wallText(i['verifiedAt']),
      'relatedIssueIds': [for (final o in i['occurrences']) o['id']],
    };
  }

  Reminder _reminder(dynamic r) => Reminder(
    r['source']?['title'] ?? 'Reminder',
    r['sourceId'],
    r['ownerId'],
    _wall(r['dueAt']),
    id: r['id'],
    type: RecordType.values.byName(r['sourceType']),
    code: r['source']?['code'] ?? '',
    state: r['status'] == 'dismissed'
        ? ReminderState.dismissed
        : ReminderState.active,
  );

  DailyUpdate _update(dynamic u) => DailyUpdate(
    authorId: _who(u['author']) ?? u['authorId'],
    taskId: u['taskId'],
    completed: u['completed'] ?? '',
    progress: u['inProgress'] ?? '',
    blockers: u['blocker'] ?? '',
    nextAction: u['nextAction'] ?? '',
    at: _wall(u['createdAt']),
    timeZone: _zone.name,
  );

  Comment _comment(dynamic c) => Comment(
    _who(c['author']) ?? c['authorId'],
    _wall(c['createdAt']),
    c['text'],
    internal: c['visibility'] == 'internal',
  );

  Effort _effort(dynamic e) => Effort(
    id: e['id'],
    version: e['version'],
    recordId: e['targetId'],
    submitterId: _who(e['submitter']),
    at: _wall(e['createdAt']),
    hours: (e['hours'] as num).toDouble(),
    note: e['note'],
    workType: e['workType'],
    status: EffortStatus.values.byName(e['status']),
    reviewerId: _who(e['reviewer']),
    reviewReason: e['reviewReason'],
    canReview: (e['can'] as List).contains('review'),
  );

  Attachment _attachment(dynamic f) => Attachment(
    f['targetId'],
    f['name'],
    _who(f['uploader']),
    _wall(f['createdAt']),
    size: f['size'],
    id: f['id'],
    notScanned: f['scanStatus'] == 'not_scanned',
  );

  static String _activityText(dynamic a) {
    final text = a['action'] == 'task.status_changed'
        ? '${TaskStatus.parse(a['from']).label} to '
              '${TaskStatus.parse(a['to']).label}'
        : a['action'] == 'task.reassigned'
        // The people added and the people removed.
        ? switch ((a['from'], a['to'])) {
            (null, null) => a['summary'],
            (null, final added) => 'Added as owner: $added',
            (final removed, null) => 'Removed as owner: $removed',
            (final removed, final added) =>
              'Owner changed from $removed to $added',
          }
        : a['summary'];
    return a['note'] == null ? text : '$text: ${a['note']}';
  }

  // Changes

  /// Sends a change, shows it with [apply], then reloads in the background,
  /// because it may have moved dates or closed reminders elsewhere.
  Future<T> _save<T>(
    String method,
    String path,
    Object? body,
    T Function(dynamic reply) apply,
  ) async {
    if (_busy) {
      throw const ApiException('BUSY', 'Still saving the last change.');
    }
    _busy = true;
    // A reload that is already running may not include this change.
    _refreshes++;
    notifyListeners();
    try {
      return apply(await _api.request(method, path, body));
    } on ApiException catch (e) {
      _session.ended(e);
      rethrow;
    } finally {
      _busy = false;
      _refreshPeople();
      notifyListeners();
      if (!_disposed) unawaited(refresh());
    }
  }

  static T _put<T extends Entity>(List<T> list, T record) {
    final at = list.indexWhere((e) => e.id == record.id);
    at < 0 ? list.insert(0, record) : list[at] = record;
    return record;
  }

  Task _putTask(dynamic t) => _put(tasks, Task.fromJson(_task(t)));
  Project _putProject(dynamic p) =>
      _put(projects, Project.fromJson(_project(p)));
  Demo _putDemo(dynamic d) => _put(demos, Demo.fromJson(_demo(d)));
  TaskRequest _putRequest(dynamic r) =>
      _put(requests, TaskRequest.fromJson(_request(r)));
  Issue _putIssue(dynamic i) => _put(issues, Issue.fromJson(_issue(i)));

  @override
  bool get canCreateProjects => me.role == 'admin' || me.role == 'lead';

  @override
  Future<List<Person>> possibleLeads() async => [
    for (final p in _items(await _api.request('GET', '/people')))
      if (p['role'] == 'admin' || p['role'] == 'lead') Person.fromJson(p),
  ];

  @override
  Future<Project> createProject({
    required String name,
    required String outcome,
    required String? clientId,
    required String leadId,
    String? categoryId,
    DateTime? start,
    DateTime? target,
  }) => _save('POST', '/projects', {
    'name': name,
    'outcome': outcome,
    'clientId': clientId,
    'internal': clientId == null,
    'categoryId': categoryId,
    'leadId': leadId,
    'status': 'active',
    'startDate': start == null ? null : _date(start),
    'targetDate': target == null ? null : _date(target),
  }, _putProject);

  @override
  Future<void> editProject(
    Project p, {
    required String? categoryId,
    required String? clientId,
  }) => _save('PATCH', '/projects/${p.id}', {
    'version': p.version,
    if (categoryId != p.categoryId) 'categoryId': categoryId,
    if (clientId != p.clientId) ...{
      'clientId': clientId,
      'internal': clientId == null,
    },
  }, _putProject);

  @override
  Future<void> editClient(
    Client c, {
    required String name,
    String? contactName,
    String? contactPhone,
  }) async {
    final changes = {
      if (name != c.name) 'name': name,
      if (contactName != c.contactName) 'contactName': contactName,
      if (contactPhone != c.contactPhone) 'contactPhone': contactPhone,
    };
    if (changes.isEmpty) return;
    await _save('PATCH', '/clients/${c.id}', {
      'version': c.version,
      ...changes,
    }, (reply) => _put(clients, Client.fromJson(reply)));
  }

  @override
  bool get isAdmin => me.role == 'admin';

  @override
  Future<void> approveRequest(TaskRequest r, List<String> ownerIds) => _save(
    'POST',
    '/task-requests/${r.id}/approve',
    {'version': r.version, 'ownerIds': ownerIds},
    _putRequest,
  );

  @override
  Future<void> declineRequest(TaskRequest r, String reason) => _save(
    'POST',
    '/task-requests/${r.id}/decline',
    {'version': r.version, 'reason': reason},
    _putRequest,
  );

  // The reload after each save brings the sorted list and its counts.
  @override
  Future<void> addCategory(String name) => _save('POST', '/categories', {
    'name': name,
  }, (reply) => categories = [...categories, Category.fromJson(reply)]);

  @override
  Future<void> renameCategory(Category c, String name) => _save(
    'PATCH',
    '/categories/${c.id}',
    {'version': c.version, 'name': name},
    (reply) => categories = [
      for (final o in categories) o.id == c.id ? Category.fromJson(reply) : o,
    ],
  );

  @override
  Future<void> removeCategory(Category c) => _save(
    'DELETE',
    '/categories/${c.id}',
    null,
    (_) => categories = [...categories.where((o) => o.id != c.id)],
  );

  @override
  Future<Task> createTask({
    required String title,
    required String projectId,
    List<String> ownerIds = const [],
    String? nextAction,
    DateTime? start,
    int? durationDays,
    List<String> dependsOn = const [],
  }) => _save('POST', '/tasks', {
    'title': title,
    'projectId': projectId,
    'ownerIds': ownerIds,
    'nextAction': nextAction,
    'startDate': start == null ? null : _date(start),
    'durationDays': durationDays,
    'dependsOn': dependsOn,
  }, _putTask);

  @override
  Future<Demo> createDemo({
    required String title,
    required String projectId,
    required String ownerId,
    required DateTime startsAt,
    required int minutes,
    required List<String> agenda,
    required List<String> clientPeople,
    List<String> teamPeople = const [],
    List<String> checklist = const [],
    String? clientNotes,
    String? internalNotes,
    bool alreadyHeld = false,
  }) => _save('POST', '/demos', {
    'title': title,
    'projectId': projectId,
    'ownerId': ownerId,
    'startsAt': _instant(startsAt),
    'timeZone': timeZone,
    'durationMinutes': minutes,
    'agenda': agenda,
    'attendees': [
      for (final name in clientPeople) {'name': name, 'side': 'client'},
      for (final name in teamPeople) {'name': name, 'side': 'internal'},
    ],
    'checklist': [
      for (final label in checklist) {'label': label},
    ],
    'clientNotes': clientNotes,
    'internalNotes': internalNotes,
    if (alreadyHeld) 'alreadyHeld': true,
  }, _putDemo);

  @override
  Future<void> editDemo(
    Demo d, {
    required List<String> agenda,
    required List<Attendee> attendees,
    required String? clientNotes,
    required String? internalNotes,
  }) async {
    // Only what changed: a demo that is over takes nothing but notes.
    final changes = {
      if (!listEquals(agenda, d.agenda)) 'agenda': agenda,
      if (!setEquals({...attendees}, {...d.attendees}))
        'attendees': [for (final a in attendees) a.toJson()],
      if (clientNotes != d.clientNotes) 'clientNotes': clientNotes,
      if (internalNotes != d.internalNotes) 'internalNotes': internalNotes,
    };
    if (changes.isEmpty) return;
    await _save('PATCH', '/demos/${d.id}', {
      'version': d.version,
      ...changes,
    }, _putDemo);
  }

  @override
  DateTime? dueOf(Task t) => t.due;

  @override
  Future<void> setStatus(Task t, TaskStatus s, {String? note}) =>
      _save('POST', '/tasks/${t.id}/transition', {
        'version': t.version,
        'to': switch (s) {
          TaskStatus.inProgress => 'in_progress',
          TaskStatus.needsReview => 'needs_review',
          _ => s.name,
        },
        'note': note,
      }, _putTask);

  @override
  Future<void> schedule(Task t, DateTime start, int days) => _save(
    'PATCH',
    '/tasks/${t.id}',
    {'version': t.version, 'startDate': _date(start), 'durationDays': days},
    _putTask,
  );

  /// Saves nothing, so there is no need to reload.
  @override
  Future<DatePreview> previewDates(Task t, DateTime start, int days) async {
    DateTime? day(dynamic d) => d == null ? null : DateTime.parse(d);
    final p = await _api.request(
      'POST',
      '/projects/${t.projectId}/schedule/preview',
      {
        'changes': [
          {'taskId': t.id, 'startDate': _date(start), 'durationDays': days},
        ],
      },
    );
    return DatePreview(p['previewId'], t.projectId, [
      for (final c in p['changes'])
        (
          code: c['code'] as String,
          title: c['title'] as String,
          before: day(c['before']['dueDate']),
          after: day(c['after']['dueDate']),
        ),
    ], canApply: p['canApply']);
  }

  @override
  Future<void> applyDates(DatePreview p) => _save(
    'POST',
    '/projects/${p.projectId}/schedule/apply',
    {'previewId': p.id},
    (reply) => _items(reply).forEach(_putTask),
  );

  @override
  Future<void> addUpdate(DailyUpdate u) {
    String? text(String s) => s.isEmpty ? null : s;
    return _save('POST', '/daily-updates', {
      'projectId': task(u.taskId!).projectId,
      'taskId': u.taskId,
      'completed': text(u.completed),
      'inProgress': text(u.progress),
      'blocker': text(u.blockers),
      'nextAction': text(u.nextAction),
    }, (reply) => updates = [_update(reply), ...updates]);
  }

  @override
  Future<void> attach(
    RecordType type,
    String recordId,
    String name,
    Uint8List bytes,
  ) => _save(
    'POST',
    '/files?targetType=${type.name}&targetId=$recordId'
        '&name=${Uri.encodeQueryComponent(name)}',
    bytes,
    (reply) => attachments = [_attachment(reply), ...attachments],
  );

  @override
  Future<Uint8List> download(Attachment a) async {
    try {
      return await _api.request('GET', '/files/${a.id}/content', null, true);
    } on ApiException catch (e) {
      _session.ended(e);
      rethrow;
    }
  }

  @override
  Future<void> removeAttachment(Attachment a) =>
      _save('DELETE', '/files/${a.id}', null, (_) => attachments.remove(a));

  /// The server closes the reminders of finished work.
  @override
  bool isDue(Reminder r) =>
      r.state != ReminderState.dismissed && !r.at.isAfter(now);

  void _putReminder(dynamic reply) {
    final r = _reminder(reply);
    final at = reminders.indexWhere((o) => o.id == r.id);
    at < 0 ? reminders.add(r) : reminders[at] = r;
  }

  @override
  Future<void> snooze(Reminder r, DateTime until) => _save(
    'POST',
    '/reminders/${r.id}/snooze',
    {'dueAt': _instant(until)},
    _putReminder,
  );

  @override
  Future<void> dismiss(Reminder r, String reason) => _save(
    'POST',
    '/reminders/${r.id}/dismiss',
    {'reason': reason},
    _putReminder,
  );

  @override
  Future<void> setReminder(Task t, DateTime at) => _save('POST', '/reminders', {
    'sourceType': 'task',
    'sourceId': t.id,
    'dueAt': _instant(at),
  }, _putReminder);

  @override
  Future<void> toggleCheck(Demo d, CheckItem c) =>
      _save('PATCH', '/demos/${d.id}', {
        'version': d.version,
        'checklist': [
          for (final x in d.checklist)
            {'label': x.label, 'done': identical(x, c) ? !x.done : x.done},
        ],
      }, _putDemo);

  @override
  Future<void> completeDemo(
    Demo d,
    String minutes, {
    List<Decision> decisions = const [],
    FollowUp? followUp,
    String? reason,
  }) => _save('POST', '/demos/${d.id}/complete', {
    'version': d.version,
    'minutes': minutes,
    'decisions': [
      for (final x in decisions)
        {
          'text': x.text,
          'ownerId': x.ownerId,
          'dueDate': x.due == null ? null : _date(x.due!),
        },
    ],
    if (followUp == null)
      'noFollowUpReason': reason
    else
      'followUp': {
        'title': followUp.title,
        'ownerId': followUp.ownerId,
        'startDate': _date(followUp.start),
        'durationDays': followUp.durationDays,
      },
  }, _putDemo);

  @override
  Future<Demo> rescheduleDemo(Demo d, DateTime startsAt, String reason) =>
      _save('POST', '/demos/${d.id}/reschedule', {
        'version': d.version,
        'reason': reason,
        'startsAt': _instant(startsAt),
        'timeZone': timeZone,
      }, _putDemo);

  @override
  Future<void> cancelDemo(Demo d, String reason) => _save(
    'POST',
    '/demos/${d.id}/cancel',
    {'version': d.version, 'reason': reason},
    _putDemo,
  );

  @override
  Future<void> markNoShow(Demo d, String whoMissed, String nextAction) => _save(
    'POST',
    '/demos/${d.id}/no-show',
    {'version': d.version, 'whoMissed': whoMissed, 'nextAction': nextAction},
    _putDemo,
  );

  @override
  Future<RepeatCheck> checkRepeats({
    required String title,
    required String projectId,
    required String product,
    required String component,
  }) => _save(
    'POST',
    '/issues/repeat-check',
    {
      'projectId': projectId,
      'product': product,
      'title': title,
      'component': component,
    },
    (reply) => RepeatCheck([
      for (final i in [...reply['exact'], ...reply['similar']]) _putIssue(i),
    ], reply['checkId']),
  );

  @override
  Future<Issue> createIssue({
    required RepeatCheck check,
    required String title,
    required String projectId,
    required String product,
    required String component,
    required String description,
    required Severity severity,
    required String assigneeId,
    String? linkTo,
  }) => _save('POST', '/issues', {
    'checkId': check.id,
    'linkToIssueId': linkTo,
    'projectId': projectId,
    'title': title,
    'description': description,
    'product': product,
    'component': component,
    'severity': severity.name,
    'assigneeId': assigneeId,
  }, _putIssue);

  @override
  Future<void> resolveIssue(Issue i, String fix) => _save(
    'POST',
    '/issues/${i.id}/resolve',
    {'version': i.version, 'resolution': fix},
    _putIssue,
  );

  @override
  Future<void> verifyIssue(Issue i) => _save('POST', '/issues/${i.id}/verify', {
    'version': i.version,
  }, _putIssue);

  @override
  Future<void> addComment(
    RecordType type,
    String recordId,
    String text, {
    required bool internal,
  }) => _save('POST', '/comments', {
    'targetType': type.name,
    'targetId': recordId,
    'text': text,
    'visibility': internal ? 'internal' : 'client',
  }, (reply) => (comments[recordId] ??= []).insert(0, _comment(reply)));

  @override
  Future<void> logEffort(
    RecordType type,
    String recordId, {
    required double hours,
    required String note,
    required String workType,
    required String component,
    required String product,
    required WorkSize size,
  }) => _save('POST', '/effort-logs', {
    'targetType': type.name,
    'targetId': recordId,
    'hours': hours,
    'note': note,
    'workType': workType,
    'component': component,
    'product': product,
    'scopeBand': size.name,
  }, (reply) => (effort[recordId] ??= []).insert(0, _effort(reply)));

  @override
  Future<void> reviewEffort(
    Effort e, {
    required bool accept,
    required String reason,
  }) => _save(
    'POST',
    '/effort-logs/${e.id}/review',
    {
      'version': e.version,
      'decision': accept ? 'verified' : 'rejected',
      'reason': reason,
    },
    (reply) => effort[e.recordId] = [
      for (final o in effortOn(e.recordId)) o.id == e.id ? _effort(reply) : o,
    ],
  );

  @override
  Future<void> reassign(Task t, List<String> ownerIds, String reason) => _save(
    'POST',
    '/tasks/${t.id}/reassign',
    {'version': t.version, 'ownerIds': ownerIds, 'reason': reason},
    _putTask,
  );

  @override
  void notifyListeners() {
    if (!_disposed) super.notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
