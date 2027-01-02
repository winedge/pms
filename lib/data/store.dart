import 'package:flutter/foundation.dart' hide Category;

import 'models.dart';

/// Holds the records the screens show. This one is the preview: it uses the
/// sample data in memory, and changes are lost when the app closes. LiveStore
/// saves the same actions on the server.
class PmsStore extends ChangeNotifier {
  PmsStore(Json j, {this.clock = DateTime.now}) {
    read(j);
  }

  /// Without records, until [read] is called.
  PmsStore.empty({this.clock = DateTime.now});

  final DateTime Function() clock;
  late DateTime today;
  late String timeZone, workspaceName, workspaceMonogram;
  late Person me;
  List<Person> people = [];
  List<Client> clients = [];
  List<Category> categories = [];

  List<Room> rooms = [];

  /// Texts that were typed in a room but not sent, by room.
  final drafts = <String, String>{};

  /// What clients asked for. Only admins and the client have them.
  List<TaskRequest> requests = [];
  List<Project> projects = [];
  List<Task> tasks = [];
  List<Demo> demos = [];
  List<Issue> issues = [];
  List<Reminder> reminders = [];
  List<DailyUpdate> updates = [];
  List<Activity> activity = [];
  // shortcut: the preview keeps file bytes in memory; LiveStore uploads them.
  List<Attachment> attachments = [];

  /// True when the records come from the server.
  bool get live => false;

  /// True for a client login, which only has its own few pages.
  bool get forClient => false;

  bool get isAdmin => true;

  /// True while a change is being saved.
  bool get busy => false;

  /// Why the records could not be updated, or null.
  String? get problem => null;

  Future<void> refresh() async {}

  // Reload only what one page shows, for the refresh every few seconds.
  Future<void> refreshTasks() async {}
  Future<void> refreshProjects() async {}
  Future<void> refreshProject(String id) async {}
  Future<void> refreshTimeline() async {}
  Future<void> refreshRecord(RecordType type, String id) async {}

  /// Loads the history, comments and files of a record while its page is open.
  void openRecord(RecordType type, String id) {}
  void closeRecord(RecordType type, String id) {}

  @protected
  void read(Json j) {
    today = DateTime.parse(j['today']);
    timeZone = j['timeZone'];
    workspaceName = j['workspace']['name'];
    workspaceMonogram = j['workspace']['monogram'];
    people = [for (final p in j['people']) Person.fromJson(p)];
    clients = [for (final c in j['clients']) Client.fromJson(c)];
    rooms = [for (final r in j['rooms']) Room.fromJson(r)];
    _said.addAll([
      for (final m in j['roomMessages'] ?? []) RoomMessage.fromJson(m),
    ]);
    requests = [for (final r in j['requests']) TaskRequest.fromJson(r)];
    categories = [for (final c in j['categories']) Category.fromJson(c)];
    projects = [for (final p in j['projects']) Project.fromJson(p)];
    tasks = [for (final t in j['tasks']) Task.fromJson(t)];
    demos = [for (final d in j['demos']) Demo.fromJson(d)];
    issues = [for (final i in j['issues']) Issue.fromJson(i)];
    comments = {
      for (final i in j['issues'])
        if (i['comments'] case final List list)
          i['id']: [for (final c in list) Comment.fromJson(c)],
    };
    updates = [
      for (final u in j['dailyUpdates'] ?? []) DailyUpdate.fromJson(u),
    ];
    reminders = [
      for (final t in j['tasks'])
        if (t['reminder'] != null)
          Reminder(
            t['title'],
            t['id'],
            t['ownerId'],
            parseWallTime(t['reminder']),
          ),
    ];
    me = person(j['currentUserId']);
  }

  /// The sample day with the device's time of day.
  DateTime get now {
    final c = clock();
    return DateTime(today.year, today.month, today.day, c.hour, c.minute);
  }

  Person person(String id) => people.firstWhere((p) => p.id == id);

  String nameOf(String? personId) => personId == null
      ? 'Needs owner'
      : people.where((p) => p.id == personId).firstOrNull?.name ??
            'Former member';

  /// Every owner's name.
  String ownersOf(Task t) =>
      t.ownerIds.isEmpty ? nameOf(null) : t.ownerIds.map(nameOf).join(', ');

  String clientName(String? id) => id == null
      ? 'Internal project'
      : clients.where((c) => c.id == id).firstOrNull?.name ?? 'Unknown client';

  /// Null while the project has no category.
  String? categoryName(String? id) =>
      categories.where((c) => c.id == id).firstOrNull?.name;

  String projectName(String id) =>
      projects.where((p) => p.id == id).firstOrNull?.name ?? 'Project';

  /// People who can own work in a project. Empty while they are loading.
  List<Person> membersOf(String? projectId) => people;

  /// Who this person may give work to: only a project's lead or an admin can
  /// give it to someone else.
  List<Person> assignableIn(String? projectId) {
    final p = projects.where((p) => p.id == projectId).firstOrNull;
    final members = membersOf(projectId);
    return p == null || p.allows('manageDates')
        ? members
        : [...members.where((m) => m.id == me.id)];
  }

  Project project(String id) => projects.firstWhere((p) => p.id == id);
  Task task(String id) => tasks.firstWhere((t) => t.id == id);
  Issue issue(String id) => issues.firstWhere((i) => i.id == id);
  Demo demo(String id) => demos.firstWhere((d) => d.id == id);

  // Creating

  bool get canCreateProjects => true;

  Future<List<Person>> possibleLeads() async => people;

  Future<Project> createProject({
    required String name,
    required String outcome,
    required String? clientId,
    required String leadId,
    String? categoryId,
    DateTime? start,
    DateTime? target,
  }) async {
    final made = Project.fromJson({
      'id': _nextId('P', projects.map((p) => p.id)),
      'name': name,
      'outcome': outcome,
      'clientId': clientId,
      'categoryId': categoryId,
      'ownerId': leadId,
    });
    projects.add(made);
    notifyListeners();
    return made;
  }

  /// Sends only what changed, because choosing the client is for admins.
  Future<void> editProject(
    Project p, {
    required String? categoryId,
    required String? clientId,
  }) async {
    projects[projects.indexOf(p)] = _copy(
      p,
      categoryId: categoryId,
      clientId: clientId,
    );
    notifyListeners();
  }

  static Project _copy(
    Project p, {
    required String? categoryId,
    required String? clientId,
  }) => Project.fromJson({
    'id': p.id,
    'name': p.name,
    'clientId': clientId,
    'categoryId': categoryId,
    'ownerId': p.ownerId,
    'product': p.product,
    'outcome': p.outcome,
  });

  Future<void> editClient(
    Client c, {
    required String name,
    String? contactName,
    String? contactPhone,
  }) async {
    clients[clients.indexOf(c)] = Client.fromJson({
      'id': c.id,
      'name': name,
      'contactName': contactName,
      'contactPhone': contactPhone,
    });
    notifyListeners();
  }

  // War Rooms

  /// Whether this person may use them.
  bool get warRooms => true;

  // shortcut: the preview has the same few messages in every room.
  final _said = <RoomMessage>[];

  Future<void> refreshRooms() async {}

  int get unreadMessages => rooms.fold(0, (sum, r) => sum + r.unread);

  Future<Room> loadRoom(String id) async => rooms.firstWhere((r) => r.id == id);

  /// The latest messages, or the ones next to a number. The flag tells whether
  /// there are more in that direction.
  Future<(List<RoomMessage>, bool)> roomMessages(
    String id, {
    int? before,
    int? after,
  }) async => ([..._said.where((m) => m.number > (after ?? 0))], false);

  Future<void> sendToRoom(
    String id,
    String text,
    List<String> mentionIds,
  ) async => _said.add(
    RoomMessage.fromJson({
      'number': _said.length + 1,
      'author': {'id': me.id, 'name': me.name},
      'text': text,
      'mentions': [
        for (final p in mentionIds) {'id': p, 'name': nameOf(p)},
      ],
      'links': const [],
      'createdAt': now.toIso8601String(),
    }),
  );

  Future<void> markRoomRead(String id, int number) async {
    for (final r in rooms.where((r) => r.id == id)) {
      r
        ..unread = 0
        ..mentioned = false;
    }
    notifyListeners();
  }

  // Task requests from clients

  Iterable<TaskRequest> get waitingRequests =>
      requests.where((r) => r.status == RequestStatus.pending);

  /// Creates a draft task for [ownerIds].
  Future<void> approveRequest(TaskRequest r, List<String> ownerIds) async {
    await createTask(
      title: r.title,
      projectId: r.projectId,
      ownerIds: ownerIds,
    );
    _decide(r, RequestStatus.approved);
  }

  Future<void> declineRequest(TaskRequest r, String reason) async =>
      _decide(r, RequestStatus.declined, reason);

  void _decide(TaskRequest r, RequestStatus status, [String? reason]) {
    requests[requests.indexOf(r)] = TaskRequest.fromJson({
      'id': r.id,
      'project': {'id': r.projectId, 'name': r.projectName},
      'requestedBy': {'name': r.requester},
      'title': r.title,
      'details': r.details,
      'status': status.name,
      'createdAt': r.createdAt.toIso8601String(),
      'reason': reason,
    });
    notifyListeners();
  }

  // Project categories

  Future<void> addCategory(String name) async {
    categories.add(
      Category.fromJson({
        'id': _nextId('K', categories.map((c) => c.id)),
        'name': name,
      }),
    );
    notifyListeners();
  }

  Future<void> renameCategory(Category c, String name) async {
    categories[categories.indexOf(c)] = Category.fromJson({
      'id': c.id,
      'name': name,
      'projectCount': c.projectCount,
    });
    notifyListeners();
  }

  /// Its projects stay and have no category afterwards.
  Future<void> removeCategory(Category c) async {
    categories.remove(c);
    projects = [
      for (final p in projects)
        p.categoryId == c.id
            ? _copy(p, categoryId: null, clientId: p.clientId)
            : p,
    ];
    notifyListeners();
  }

  /// A new task is a draft.
  Future<Task> createTask({
    required String title,
    required String projectId,
    List<String> ownerIds = const [],
    String? nextAction,
    DateTime? start,
    int? durationDays,
    List<String> dependsOn = const [],
  }) async {
    final made = Task.fromJson({
      'id': _nextId('T', tasks.map((t) => t.id)),
      'title': title,
      'projectId': projectId,
      'ownerIds': ownerIds,
      'status': 'Draft',
      'start': start?.toIso8601String(),
      'durationDays': durationDays,
      'dependsOn': dependsOn,
      'nextAction': nextAction,
    });
    tasks.add(made);
    _log(made.id, 'Task created');
    notifyListeners();
    return made;
  }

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
  }) async {
    final made = Demo.fromJson({
      'id': _nextId('D', demos.map((d) => d.id)),
      'title': title,
      'projectId': projectId,
      'clientId': project(projectId).clientId,
      'ownerId': ownerId,
      'startsAt': startsAt.toIso8601String(),
      'timeZone': timeZone,
      'attendees': [
        for (final name in clientPeople) {'name': name, 'side': 'client'},
        for (final name in teamPeople) {'name': name, 'side': 'internal'},
      ],
      'agenda': agenda,
      'checklist': [
        for (final c in checklist) {'label': c, 'done': false},
      ],
      'clientNotes': clientNotes,
      'internalNotes': internalNotes,
      'completed': false,
    });
    demos.add(made);
    _log(made.id, 'Demo scheduled');
    notifyListeners();
    return made;
  }

  // Schedule

  /// The last working day of [t], or null while any input is missing.
  DateTime? dueOf(Task t) {
    final days = t.durationDays;
    var day = t.start;
    if (day == null || days == null) return null;
    for (final id in t.dependsOn) {
      final due = dueOf(task(id));
      if (due == null) return null;
      if (!day!.isAfter(due)) day = addDays(due, 1);
    }
    day = _workday(day!);
    for (var i = 1; i < days; i++) {
      day = _workday(addDays(day!, 1));
    }
    return day;
  }

  @protected
  static DateTime addDays(DateTime d, int n) =>
      DateTime(d.year, d.month, d.day + n);

  // shortcut: Monday to Friday, no holidays; add a holiday list when the API has one.
  static DateTime _workday(DateTime d) =>
      d.weekday > 5 ? addDays(d, 8 - d.weekday) : d;

  bool isOverdue(Task t) => t.isOpen && (dueOf(t)?.isBefore(today) ?? false);

  int _byDue(Task a, Task b) {
    final x = dueOf(a), y = dueOf(b);
    if (x == null || y == null) return x == y ? 0 : (x == null ? 1 : -1);
    return x.compareTo(y);
  }

  List<Task> get openTasks =>
      tasks.where((t) => t.isOpen).toList()..sort(_byDue);

  List<Task> get attention => openTasks
      .where(
        (t) =>
            isOverdue(t) ||
            t.status == TaskStatus.blocked ||
            t.status == TaskStatus.needsReview,
      )
      .toList();

  Task? get nextMove => openTasks
      .where(
        (t) => t.ownerIds.contains(me.id) && t.status != TaskStatus.blocked,
      )
      .firstOrNull;

  List<Demo> get upcomingDemos =>
      demos.where((d) => d.isScheduled).toList()
        ..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  void _log(String recordId, String text) =>
      activity.insert(0, Activity(recordId, text, me.id, now));

  bool canContribute(String projectId) =>
      projects.any((p) => p.id == projectId && p.allows('contribute'));

  Future<void> setStatus(Task t, TaskStatus s, {String? note}) async {
    final text = (note ?? '').trim();
    if (!t.status.next.contains(s)) {
      throw ArgumentError('${t.status.label} cannot move to ${s.label}.');
    }
    if (t.status.noteFor(s) != null && text.isEmpty) {
      throw ArgumentError('A note is required.');
    }
    _log(
      t.id,
      '${t.status.label} to ${s.label}${text.isEmpty ? '' : ': $text'}',
    );
    t.status = s;
    notifyListeners();
  }

  /// [ownerIds] is the full new list.
  Future<void> reassign(Task t, List<String> ownerIds, String reason) async {
    final before = ownersOf(t);
    t.ownerIds = ownerIds;
    _log(t.id, '$before to ${ownersOf(t)}: $reason');
    notifyListeners();
  }

  Future<void> schedule(Task t, DateTime start, int days) async {
    t
      ..start = start
      ..durationDays = days;
    _log(t.id, 'Dates added');
    notifyListeners();
  }

  Future<DatePreview> previewDates(Task t, DateTime start, int days) async {
    void set(DateTime? s, int? d) => t
      ..start = s
      ..durationDays = d;
    final before = {for (final o in tasks) o: dueOf(o)};
    final (oldStart, oldDays) = (t.start, t.durationDays);
    set(start, days);
    final moves = [
      for (final MapEntry(key: o, value: due) in before.entries)
        if (dueOf(o) != due)
          (code: o.code, title: o.title, before: due, after: dueOf(o)),
    ];
    set(oldStart, oldDays);
    return DatePreview(
      '',
      t.projectId,
      moves,
      canApply: t.allows('changeDates'),
      apply: () => set(start, days),
    );
  }

  Future<void> applyDates(DatePreview p) async {
    p.apply!();
    notifyListeners();
  }

  Future<void> addUpdate(DailyUpdate u) async {
    updates.insert(0, u);
    notifyListeners();
  }

  // Attachments

  static const maxAttachmentBytes = 10 * 1024 * 1024;

  List<Attachment> attachmentsFor(String recordId) =>
      attachments.where((a) => a.recordId == recordId).toList();

  Future<void> attach(
    RecordType type,
    String recordId,
    String name,
    Uint8List bytes,
  ) async {
    attachments.add(
      Attachment(recordId, name, me.id, now, size: bytes.length, bytes: bytes),
    );
    notifyListeners();
  }

  Future<Uint8List> download(Attachment a) async => a.bytes!;

  Future<void> removeAttachment(Attachment a) async {
    attachments.remove(a);
    notifyListeners();
  }

  // Reminders

  Reminder? reminderFor(String taskId) => reminders
      .where((r) => r.recordId == taskId && r.state != ReminderState.dismissed)
      .firstOrNull;

  bool isDue(Reminder r) =>
      task(r.recordId).isOpen &&
      switch (r.state) {
        ReminderState.active => r.at.isBefore(addDays(today, 1)),
        ReminderState.snoozed => !r.at.isAfter(now),
        ReminderState.dismissed => false,
      };

  int get dueReminderCount => reminders.where(isDue).length;

  Future<void> snooze(Reminder r, DateTime until) async {
    r
      ..at = until
      ..state = ReminderState.snoozed;
    _log(r.recordId, 'Reminder snoozed');
    notifyListeners();
  }

  Future<void> dismiss(Reminder r, String reason) async {
    final text = _required(reason);
    r.state = ReminderState.dismissed;
    _log(r.recordId, 'Reminder dismissed: $text');
    notifyListeners();
  }

  Future<void> setReminder(Task t, DateTime at) async {
    final r = reminderFor(t.id);
    if (r == null) {
      reminders.add(Reminder(t.title, t.id, me.id, at));
    } else {
      r
        ..at = at
        ..state = ReminderState.active;
    }
    _log(t.id, 'Reminder set');
    notifyListeners();
  }

  // Demos

  Future<void> editDemo(
    Demo d, {
    required List<String> agenda,
    required List<Attendee> attendees,
    required String? clientNotes,
    required String? internalNotes,
  }) async {
    d
      ..agenda = agenda
      ..attendees = attendees
      ..clientNotes = clientNotes
      ..internalNotes = internalNotes;
    notifyListeners();
  }

  Future<void> toggleCheck(Demo d, CheckItem c) async {
    c.done = !c.done;
    notifyListeners();
  }

  /// Needs minutes, and a follow-up task or a reason why there is none.
  Future<void> completeDemo(
    Demo d,
    String minutes, {
    List<Decision> decisions = const [],
    FollowUp? followUp,
    String? reason,
  }) async {
    if (followUp == null && (reason ?? '').trim().isEmpty) {
      throw ArgumentError('A follow-up task or a reason is required.');
    }
    d
      ..minutes = _required(minutes)
      ..decisions = decisions
      ..noFollowUpReason = followUp == null ? reason!.trim() : null
      ..followUpTaskId = null;
    if (followUp != null) {
      d.followUpTaskId = _nextId('T', tasks.map((t) => t.id));
      tasks.add(
        Task.fromJson({
          'id': d.followUpTaskId,
          'title': followUp.title,
          'projectId': d.projectId,
          'ownerId': followUp.ownerId,
          'status': 'Ready',
          'start': followUp.start.toIso8601String(),
          'durationDays': followUp.durationDays,
          'dependsOn': <String>[],
          'nextAction': followUp.title,
        }),
      );
    }
    _closeDemo(d, DemoStatus.completed);
  }

  Future<Demo> rescheduleDemo(Demo d, DateTime startsAt, String reason) async {
    d.reason = _required(reason);
    final moved = Demo.moved(d, _nextId('D', demos.map((d) => d.id)), startsAt);
    demos.add(moved);
    _closeDemo(d, DemoStatus.rescheduled);
    return moved;
  }

  Future<void> cancelDemo(Demo d, String reason) async {
    d.reason = _required(reason);
    _closeDemo(d, DemoStatus.canceled);
  }

  Future<void> markNoShow(Demo d, String whoMissed, String nextAction) async {
    d
      ..reason = _required(whoMissed)
      ..nextAction = _required(nextAction);
    _closeDemo(d, DemoStatus.noShow);
  }

  void _closeDemo(Demo d, DemoStatus status) {
    d.status = status;
    _log(d.id, 'Demo marked ${status.label}');
    notifyListeners();
  }

  static String _required(String s) => s.trim().isEmpty
      ? throw ArgumentError('This text is required.')
      : s.trim();

  static String _nextId(String prefix, Iterable<String> ids) {
    final last = ids
        .map((id) => int.parse(id.split('-').last))
        .fold(0, (a, b) => a > b ? a : b);
    return '$prefix-${'${last + 1}'.padLeft(3, '0')}';
  }

  // Issues

  // shortcut: no Unicode NFKC, so accented look-alikes may differ; the server's
  // repeat check should do that part.
  static String _normal(String s) => s
      .toLowerCase()
      .replaceAll(RegExp(r'[^\p{L}\p{M}\p{N}]+', unicode: true), ' ')
      .trim();

  static Set<String> _words(String s) =>
      _normal(s).split(' ').where((w) => w.length > 3).toSet();

  /// Earlier issues for the same client and product only, same titles first.
  List<Issue> similarIssues(String title, String projectId, String component) {
    final name = _normal(title);
    if (name.isEmpty) return [];
    final words = _words(title);
    final part = component.trim().toLowerCase();
    final p = project(projectId);
    bool same(Issue i) => _normal(i.title) == name;
    final found = issues.where((i) {
      if (i.product != p.product) return false;
      if (project(i.projectId).clientId != p.clientId) return false;
      if (same(i)) return true;
      final shared = _words(i.title).intersection(words).length;
      return shared >= 2 || (shared == 1 && i.component.toLowerCase() == part);
    });
    return [...found.where(same), ...found.where((i) => !same(i))];
  }

  /// Must run before [createIssue], with the same title, project and product.
  Future<RepeatCheck> checkRepeats({
    required String title,
    required String projectId,
    required String product,
    required String component,
  }) async => RepeatCheck(similarIssues(title, projectId, component));

  /// [linkTo] is the earlier issue this one repeats, or null if none does.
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
  }) async {
    final issue = Issue(
      id: _nextId('I', issues.map((i) => i.id)),
      title: title,
      product: product,
      projectId: projectId,
      component: component,
      description: description,
      severity: severity,
      creatorId: me.id,
      assigneeId: assigneeId,
      createdAt: now,
      relatedIssueIds: [?linkTo],
    );
    issues.insert(0, issue);
    for (final i in check.matches) {
      _log(
        issue.id,
        i.id == linkTo
            ? 'Linked as a repeat of ${i.code}'
            : 'Marked as different from ${i.code}',
      );
    }
    notifyListeners();
    return issue;
  }

  /// Issues matching every word of [query] in their ID, title, product,
  /// component or project.
  List<Issue> searchIssues(String query) {
    final words = _normal(query).split(' ');
    return issues.where((i) {
      final text = _normal(
        '${i.code} ${i.title} ${i.product} ${i.component} '
        '${projectName(i.projectId)}',
      );
      return words.every(text.contains);
    }).toList();
  }

  Future<void> resolveIssue(Issue i, String fix) async {
    i
      ..resolution = _required(fix)
      ..resolvedAt = now;
    notifyListeners();
  }

  Future<void> verifyIssue(Issue i) async {
    if (!i.resolved) throw ArgumentError('Resolve the issue first.');
    i
      ..resolutionVerified = true
      ..verifiedById = me.id
      ..verifiedAt = now;
    notifyListeners();
  }

  // Work hours

  /// By record, newest first.
  Map<String, List<Effort>> effort = {};
  List<Effort> effortOn(String recordId) => effort[recordId] ?? const [];

  Future<void> logEffort(
    RecordType type,
    String recordId, {
    required double hours,
    required String note,
    required String workType,
    required String component,
    required String product,
    required WorkSize size,
  }) async {
    (effort[recordId] ??= []).insert(
      0,
      Effort(
        recordId: recordId,
        submitterId: me.id,
        at: now,
        hours: hours,
        note: note,
        workType: workType,
      ),
    );
    notifyListeners();
  }

  Future<void> reviewEffort(
    Effort e, {
    required bool accept,
    required String reason,
  }) async {
    e
      ..status = accept ? EffortStatus.verified : EffortStatus.rejected
      ..reviewerId = me.id
      ..reviewReason = reason;
    notifyListeners();
  }

  // Comments

  /// By record, newest first.
  Map<String, List<Comment>> comments = {};
  List<Comment> commentsOn(String recordId) => comments[recordId] ?? const [];

  Future<void> addComment(
    RecordType type,
    String recordId,
    String text, {
    required bool internal,
  }) async {
    (comments[recordId] ??= []).insert(
      0,
      Comment(me.id, now, text, internal: internal),
    );
    notifyListeners();
  }
}
