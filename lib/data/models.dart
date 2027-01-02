import 'dart:typed_data';

typedef Json = Map<String, dynamic>;

enum TaskStatus {
  draft('Draft'),
  ready('Ready'),
  inProgress('In progress'),
  needsReview('Needs review'),
  blocked('Blocked'),
  done('Done'),
  cancelled('Cancelled');

  const TaskStatus(this.label);
  final String label;

  // shortcut: accepts the old sample labels; drop them once sample.json changes.
  static TaskStatus parse(String s) =>
      switch (s.toLowerCase().replaceAll('_', ' ')) {
        'to do' => ready,
        'in review' => needsReview,
        final v => values.firstWhere((e) => e.label.toLowerCase() == v),
      };

  /// The allowed next steps. The server must enforce the same ones.
  List<TaskStatus> get next => switch (this) {
    draft => const [ready, cancelled],
    ready => const [inProgress, blocked, cancelled],
    inProgress => const [needsReview, blocked, done],
    needsReview => const [inProgress, done],
    blocked => const [ready, inProgress, cancelled],
    done || cancelled => const [],
  };

  /// What to ask before moving to [to], or null when no note is needed.
  String? noteFor(TaskStatus to) => switch ((this, to)) {
    (needsReview, _) => 'Review comment',
    (_, cancelled) => 'Why is it cancelled?',
    (_, blocked) => 'What is blocking it?',
    (blocked, _) => 'How was the blocker cleared?',
    (_, done) => 'What was completed?',
    _ => null,
  };
}

enum DemoStatus {
  scheduled('Scheduled'),
  rescheduled('Rescheduled'),
  completed('Completed'),
  canceled('Canceled'),
  noShow('No-show');

  const DemoStatus(this.label);
  final String label;
}

enum Severity {
  low('Low'),
  medium('Medium'),
  high('High'),
  critical('Critical');

  const Severity(this.label);
  final String label;
}

enum ReminderState { active, snoozed, dismissed }

// shortcut: keeps the wall-clock time and drops the offset, because all sample
// times share one zone; use the timezone package once the API mixes zones.
DateTime parseWallTime(String iso) => DateTime.parse(iso.substring(0, 19));

String initialsOf(String name) =>
    name.split(' ').where((p) => p.isNotEmpty).take(2).map((p) => p[0]).join();

DateTime? _day(Object? v) => v == null ? null : DateTime.parse(v as String);
List<String> _strings(Object? v) => (v as List).cast<String>();

/// What tasks, projects, demos and issues share. The preview has no versions or
/// permissions, so everything is allowed there.
abstract class Entity {
  Entity(this.id) : code = id, version = 0, can = null;
  Entity.fromJson(Json j)
    : id = j['id'],
      code = j['code'] ?? j['id'],
      version = j['version'] ?? 0,
      can = j['can'] == null ? null : _strings(j['can']).toSet();

  /// [code] is the short ID people read, such as T-204.
  final String id, code;
  final int version;
  final Set<String>? can;

  bool allows(String action) => can?.contains(action) ?? true;
}

class Person {
  Person.fromJson(Json j)
    : id = j['id'],
      name = j['name'],
      role = j['role'] ?? '';
  final String id, name, role;

  String get firstName => name.split(' ').first;
}

class Client extends Entity {
  Client.fromJson(super.j)
    : name = j['name'],
      contactName = j['contactName'],
      contactPhone = j['contactPhone'],
      super.fromJson();
  final String name;

  /// Null for read-only people too.
  final String? contactName, contactPhone;
}

/// A project's War Room. Its [id] is the project's.
class Room {
  Room.fromJson(Json j)
    : id = j['project']['id'],
      name = j['project']['name'],
      can = _strings(j['can']).toSet(),
      unread = j['unread'],
      mentioned = j['mentioned'],
      lastRead = j['lastRead'] ?? 0,
      last = switch (j['lastMessage']) {
        null => null,
        final m => (
          author: m['author']['name'],
          text: m['text'],
          at: parseWallTime(m['createdAt']),
        ),
      },
      people = [for (final p in j['people'] ?? []) Person.fromJson(p)];
  final String id, name;
  final Set<String> can;
  int unread, lastRead;

  /// An unread message mentions this person.
  bool mentioned;

  /// The text is null for an admin who isn't in the project.
  final ({String author, String? text, DateTime at})? last;

  /// Who can be mentioned. Only filled when the room itself is loaded.
  final List<Person> people;

  bool allows(String action) => can.contains(action);
}

class RoomMessage {
  RoomMessage.fromJson(Json j)
    : number = j['number'],
      author = Person.fromJson(j['author']),
      text = j['text'],
      mentions = [for (final p in j['mentions']) Person.fromJson(p)],
      links = [
        for (final l in j['links'])
          if (RecordType.values.asNameMap()[l['targetType']] case final type?)
            (code: l['code'], type: type, id: l['targetId']),
      ],
      at = parseWallTime(j['createdAt']);

  /// 1, 2, 3 in each room.
  final int number;
  final Person author;
  final String text;
  final List<Person> mentions;
  final List<({String code, RecordType type, String id})> links;
  final DateTime at;
}

enum RequestStatus {
  pending('Waiting'),
  approved('Approved'),
  declined('Declined');

  const RequestStatus(this.label);
  final String label;
}

/// A task a client asked for. An admin approves or declines it.
class TaskRequest extends Entity {
  TaskRequest.fromJson(super.j)
    : projectId = j['project']['id'],
      projectName = j['project']['name'],
      requester = j['requestedBy']['name'],
      title = j['title'],
      details = j['details'],
      status = RequestStatus.values.byName(j['status']),
      createdAt = parseWallTime(j['createdAt']),
      reason = j['reason'],
      super.fromJson();
  final String projectId, projectName, requester, title;

  /// [reason] says why it was declined.
  final String? details, reason;
  final RequestStatus status;
  final DateTime createdAt;
}

/// What kind of project it is. Admins choose the list.
class Category {
  Category.fromJson(Json j)
    : id = j['id'],
      name = j['name'],
      version = j['version'] ?? 0,
      projectCount = j['projectCount'] ?? 0;
  final String id, name;
  final int version, projectCount;
}

class Project extends Entity {
  Project.fromJson(super.j)
    : name = j['name'],
      clientId = j['clientId'],
      categoryId = j['categoryId'],
      ownerId = j['ownerId'],
      product = j['product'],
      outcome = j['outcome'],
      super.fromJson();
  final String name;

  /// Null for an internal project, and while there is no lead.
  final String? clientId, ownerId;
  final String? categoryId, product, outcome;

  /// Demos are for clients.
  bool get canAddDemo => clientId != null && allows('contribute');
}

class Task extends Entity {
  Task.fromJson(super.j)
    : title = j['title'],
      projectId = j['projectId'],
      ownerIds = _strings(j['ownerIds'] ?? [?j['ownerId']]),
      status = TaskStatus.parse(j['status']),
      start = _day(j['start']),
      durationDays = j['durationDays'],
      estimate = switch (j['estimate']) {
        {'low': final low, 'high': final high, 'basis': final basis} =>
          '$low to $high hours · $basis',
        _ => null,
      },
      dependsOn = _strings(j['dependsOn']),
      nextAction = j['nextAction'],
      due = _day(j['dueDate']),
      _next = j['nextStatuses'] == null
          ? null
          : _strings(j['nextStatuses']).map(TaskStatus.parse).toList(),
      super.fromJson();
  final String title, projectId;

  /// Everyone who owns the task, all equal.
  List<String> ownerIds;
  final List<String> dependsOn;

  /// Worked out by the server. The preview calculates it instead.
  final DateTime? due;
  final List<TaskStatus>? _next;

  /// The status changes this person may make now. A finished task stays closed.
  List<TaskStatus> get next => isDone ? const [] : _next ?? status.next;
  final String? nextAction;

  /// The team's own range and what it is based on.
  final String? estimate;
  TaskStatus status;
  DateTime? start;
  int? durationDays;

  bool get isDone => status == TaskStatus.done;
  bool get isOpen => !isDone && status != TaskStatus.cancelled;
}

class CheckItem {
  CheckItem(this.label) : done = false;
  CheckItem.fromJson(Json j) : label = j['label'], done = j['done'];
  final String label;
  bool done;
}

class Attendee {
  const Attendee(this.name, {required this.client})
    : role = null,
      invited = true,
      attended = null;
  Attendee.fromJson(Json j)
    : name = j['name'],
      role = j['role'],
      client = j['side'] == 'client',
      invited = j['invited'] ?? true,
      attended = j['attended'];
  final String name;
  final String? role;

  /// From the client, not from the team.
  final bool client, invited;
  final bool? attended;

  String get label => role == null ? name : '$name ($role)';

  Json toJson() => {
    'name': name,
    'role': role,
    'side': client ? 'client' : 'internal',
    'invited': invited,
    'attended': attended,
  };
}

class Decision {
  Decision(this.text, this.ownerId, this.due);
  Decision.fromJson(Json j)
    : text = j['text'],
      ownerId = j['ownerId'],
      due = _day(j['dueDate']);
  final String text;
  final String? ownerId;
  final DateTime? due;
}

/// What a date change would move. Nothing changes until it is approved.
class DatePreview {
  const DatePreview(
    this.id,
    this.projectId,
    this.moves, {
    required this.canApply,
    this.apply,
  });
  final String id, projectId;
  final List<({String code, String title, DateTime? before, DateTime? after})>
  moves;
  final bool canApply;

  /// Only for the sample data; the server keeps its own previews.
  final void Function()? apply;
}

/// The task to create when a demo is completed.
class FollowUp {
  const FollowUp(this.title, this.ownerId, this.start, this.durationDays);
  final String title, ownerId;
  final DateTime start;
  final int durationDays;
}

class Demo extends Entity {
  /// The new record for a moved demo. [from] keeps its own date and history.
  Demo.moved(Demo from, super.id, this.startsAt)
    : title = from.title,
      clientId = from.clientId,
      projectId = from.projectId,
      ownerId = from.ownerId,
      timeZone = from.timeZone,
      attendees = from.attendees,
      agenda = from.agenda,
      checklist = [for (final c in from.checklist) CheckItem(c.label)],
      clientNotes = from.clientNotes,
      internalNotes = from.internalNotes,
      status = DemoStatus.scheduled,
      followUpTaskId = from.followUpTaskId,
      rescheduledFromId = from.id;
  Demo.fromJson(super.j)
    : title = j['title'],
      clientId = j['clientId'],
      projectId = j['projectId'],
      ownerId = j['ownerId'],
      startsAt = parseWallTime(j['startsAt']),
      timeZone = j['timeZone'],
      attendees = [for (final a in j['attendees']) Attendee.fromJson(a)],
      agenda = _strings(j['agenda']),
      checklist = [for (final c in j['checklist']) CheckItem.fromJson(c)],
      clientNotes = j['clientNotes'],
      internalNotes = j['internalNotes'],
      status = j['status'] == null
          ? (j['completed'] ? DemoStatus.completed : DemoStatus.scheduled)
          : DemoStatus.values.firstWhere(
              (s) => s.name.toLowerCase() == j['status'].replaceAll('_', ''),
            ),
      reason = j['reason'],
      nextAction = j['nextAction'],
      decisions = [for (final d in j['decisions'] ?? []) Decision.fromJson(d)],
      minutes = j['outcome'],
      followUpTaskId = j['followUpTaskId'],
      noFollowUpReason = j['noFollowUpReason'],
      rescheduledFromId = j['rescheduledFromId'],
      super.fromJson();
  final String title, clientId, projectId, ownerId, timeZone;

  /// [internalNotes] is also null for people who may not see them.
  String? clientNotes, internalNotes;
  final DateTime startsAt;
  List<Attendee> attendees;
  List<String> agenda;
  final List<CheckItem> checklist;
  final String? rescheduledFromId;
  DemoStatus status;
  String? minutes, followUpTaskId, noFollowUpReason;

  /// Why it moved or was canceled, or who missed it.
  String? reason, nextAction;
  List<Decision> decisions = const [];

  bool get isScheduled => status == DemoStatus.scheduled;
}

class Comment {
  Comment(this.authorId, this.at, this.text, {required this.internal});
  Comment.fromJson(Json j)
    : authorId = j['authorId'],
      at = parseWallTime(j['at']),
      text = j['text'],
      internal = j['visibility'] == 'internal';
  final String authorId, text;
  final DateTime at;
  final bool internal;
}

enum EffortStatus { pending, verified, rejected }

enum WorkSize {
  small('Small'),
  medium('Medium'),
  large('Large');

  const WorkSize(this.label);
  final String label;
}

/// Hours someone spent on a finished record.
class Effort {
  Effort({
    this.id = '',
    this.version = 1,
    required this.recordId,
    required this.submitterId,
    required this.at,
    required this.hours,
    required this.note,
    required this.workType,
    this.status = EffortStatus.pending,
    this.reviewerId,
    this.reviewReason,
    this.canReview = false,
  });
  final String id, recordId, note, workType;
  final String? submitterId;
  final int version;
  final DateTime at;
  final double hours;
  final bool canReview;
  EffortStatus status;
  String? reviewerId, reviewReason;

  String get hoursText {
    final n = hours == hours.roundToDouble() ? '${hours.round()}' : '$hours';
    return n == '1' ? '1 hour' : '$n hours';
  }
}

class Issue extends Entity {
  Issue({
    required String id,
    required this.title,
    required this.product,
    required this.projectId,
    required this.component,
    required this.description,
    required this.severity,
    required this.creatorId,
    required this.assigneeId,
    required this.createdAt,
    required this.relatedIssueIds,
  }) : contributorIds = const [],
       resolvedAt = null,
       resolution = null,
       relatedTaskIds = const [],
       super(id);
  Issue.fromJson(super.j)
    : title = j['title'],
      product = j['product'],
      projectId = j['projectId'],
      component = j['component'],
      description = j['description'],
      severity = j['severity'] == null
          ? null
          : Severity.values.byName(j['severity']),
      creatorId = j['creatorId'],
      assigneeId = j['assigneeId'],
      contributorIds = _strings(j['contributorIds']),
      createdAt = parseWallTime(j['createdAt']),
      resolvedAt = j['resolvedAt'] == null
          ? null
          : parseWallTime(j['resolvedAt']),
      resolution = j['resolution'],
      resolutionVerified = j['resolutionVerified'],
      verifiedById = j['verifiedById'],
      verifiedAt = j['verifiedAt'] == null
          ? null
          : parseWallTime(j['verifiedAt']),
      relatedIssueIds = _strings(j['relatedIssueIds']),
      relatedTaskIds = _strings(j['relatedTaskIds']),
      super.fromJson();
  final String title, product, projectId, component, creatorId;
  final String? assigneeId;
  final List<String> contributorIds, relatedIssueIds, relatedTaskIds;
  final DateTime createdAt;
  DateTime? resolvedAt;
  String? resolution;
  bool resolutionVerified = false;
  String? verifiedById;
  DateTime? verifiedAt;

  /// Null on the older sample issues.
  final String? description;
  final Severity? severity;

  bool get resolved => resolvedAt != null;
}

class DailyUpdate {
  DailyUpdate({
    required this.authorId,
    required this.taskId,
    required this.completed,
    required this.progress,
    required this.blockers,
    required this.nextAction,
    required this.at,
    required this.timeZone,
  });
  DailyUpdate.fromJson(Json j)
    : authorId = j['authorId'],
      taskId = j['taskId'],
      completed = j['completed'],
      progress = j['progress'],
      blockers = j['blockers'],
      nextAction = j['nextAction'],
      at = parseWallTime(j['at']),
      timeZone = j['timeZone'];
  final String authorId, completed, progress, blockers, nextAction;
  final String timeZone;
  final String? taskId;
  final DateTime at;
}

/// Kinds of record that can have files, comments, history and reminders.
enum RecordType { task, issue, demo, request, room }

/// Earlier issues to look at before a new one is created.
class RepeatCheck {
  const RepeatCheck(this.matches, [this.id]);
  final List<Issue> matches;

  /// The server's receipt for this check. Null in the preview.
  final String? id;
}

class Reminder {
  Reminder(
    this.text,
    this.recordId,
    this.ownerId,
    this.at, {
    this.id = '',
    this.type = RecordType.task,
    String? code,
    this.state = ReminderState.active,
  }) : code = code ?? recordId;
  final String id, text, recordId, ownerId, code;
  final RecordType type;
  DateTime at;
  ReminderState state;
}

/// A file on a task or an issue.
class Attachment {
  Attachment(
    this.recordId,
    this.name,
    this.byId,
    this.at, {
    required this.size,
    this.bytes,
    this.id = '',
    this.notScanned = false,
  });
  final String id, recordId, name;
  final bool notScanned;
  final String? byId;
  final int size;

  /// Null until the file is downloaded.
  final Uint8List? bytes;
  final DateTime at;

  bool get isImage => RegExp(
    r'\.(png|jpe?g|gif|webp|bmp)$',
    caseSensitive: false,
  ).hasMatch(name);
}

/// One audit line on a task or an issue.
class Activity {
  Activity(this.recordId, this.text, this.byId, this.at);
  final String recordId, text;
  final String? byId;
  final DateTime at;
}
