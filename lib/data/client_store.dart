import 'dart:async';

import 'package:flutter/foundation.dart' hide Category;
import 'package:timezone/data/latest_all.dart' as zones;
import 'package:timezone/timezone.dart' as tz;

import '../api/client.dart';
import 'models.dart';
import 'session.dart';
import 'store.dart';

/// A project as its client sees it.
class ClientProject extends Entity {
  ClientProject.fromJson(
    super.j, {
    this.tasks = const [],
    this.demos = const [],
  }) : name = j['name'],
       start = _day(j['startDate']),
       target = _day(j['targetDate']),
       done = j['progress']['done'],
       total = j['progress']['total'],
       milestones = [
         for (final m in j['milestones'])
           (title: m['title'], day: _day(m['currentDate']), done: m['done']),
       ],
       super.fromJson();
  final String name;
  final DateTime? start, target;
  final int done, total;
  final List<({String title, DateTime? day, bool done})> milestones;

  /// Empty until the project's page has loaded them.
  final List<Task> tasks;
  final List<Demo> demos;

  static DateTime? _day(Object? v) =>
      v == null ? null : DateTime.parse(v as String);
}

typedef ClientComment = ({String author, DateTime at, String text});

/// What a client login may see. It only uses the server's /client addresses,
/// which leave out everything internal. It belongs to one sign-in.
class ClientStore extends PmsStore {
  ClientStore(this._session, {super.clock}) : super.empty() {
    zones.initializeTimeZones();
  }

  final Session _session;
  late tz.Location _zone;
  bool loaded = false, _busy = false, _disposed = false;
  String? _problem;

  /// Raised by a save, so that an older reload can't undo what it shows.
  int _run = 0;

  List<ClientProject> own = [];
  final _comments = <String, List<ClientComment>>{};

  /// Null while they are loading.
  List<ClientComment>? commentsFor(String id) => _comments[id];

  @override
  bool get live => true;
  @override
  bool get forClient => true;
  @override
  bool get isAdmin => false;
  @override
  bool get canCreateProjects => false;
  @override
  bool get busy => _busy;
  @override
  String? get problem => _problem;

  Future<dynamic> _get(String path) => _session.api.request('GET', path);

  @override
  Future<void> refresh() => _load(() async {
    final [me, projects, asked] = await Future.wait([
      _get('/me'),
      _get('/client/projects'),
      _get('/client/requests'),
    ]);
    return () {
      _zone = tz.getLocation(me['workspace']['timeZone']);
      timeZone = _zone.name;
      workspaceName = me['client']['name'];
      final before = {for (final p in own) p.id: p};
      own = [
        for (final p in projects['items'])
          ClientProject.fromJson(
            p,
            tasks: before[p['id']]?.tasks ?? const [],
            demos: before[p['id']]?.demos ?? const [],
          ),
      ];
      requests = [for (final r in asked['items']) _request(r)];
      loaded = true;
    };
  });

  @override
  Future<void> refreshProject(String id) => _load(() async {
    final p = await _get('/client/projects/$id');
    return () {
      final project = ClientProject.fromJson(
        p,
        tasks: [
          for (final t in p['tasks'])
            Task.fromJson({
              ...t,
              'projectId': id,
              'ownerIds': const <String>[],
              'dependsOn': const <String>[],
              'can': const <String>[],
            }),
        ],
        demos: [
          for (final d in p['demos'])
            Demo.fromJson({
              ...d,
              'projectId': id,
              'clientId': '',
              'ownerId': '',
              'startsAt': _wall(d['startsAt']).toIso8601String(),
              'timeZone': timeZone,
              'attendees': const <String>[],
              'checklist': const [],
              'can': const <String>[],
            }),
        ],
      );
      own = [for (final o in own) o.id == id ? project : o];
    };
  });

  Future<void> refreshComments(RecordType type, String id) => _load(() async {
    final found = <ClientComment>[];
    String? cursor;
    do {
      final page = await _get(
        '/client/comments?targetType=${type.name}&targetId=$id'
        '${cursor == null ? '' : '&cursor=${Uri.encodeQueryComponent(cursor)}'}',
      );
      for (final c in page['items']) {
        found.add((
          author: c['author']['name'],
          at: _wall(c['createdAt']),
          text: c['text'],
        ));
      }
      cursor = page['nextCursor'];
    } while (cursor != null);
    return () => _comments[id] = found;
  });

  Future<void> askForTask(
    String projectId,
    String title,
    String? details,
  ) async {
    if (_busy) {
      throw const ApiException('BUSY', 'Still saving the last change.');
    }
    _busy = true;
    _run++;
    notifyListeners();
    try {
      final reply = await _session.api.request('POST', '/client/requests', {
        'projectId': projectId,
        'title': title,
        'details': details,
      });
      requests = [_request(reply), ...requests];
    } on ApiException catch (e) {
      _session.ended(e);
      rethrow;
    } finally {
      _busy = false;
      notifyListeners();
    }
  }

  /// Runs what [read] returns once its replies are in. A failure keeps the old
  /// records and sets [problem].
  Future<void> _load(Future<void Function()> Function() read) async {
    final run = _run;
    bool outdated() => _disposed || run != _run;
    try {
      final show = await read();
      if (outdated()) return;
      show();
      _problem = null;
    } on ApiException catch (e) {
      if (outdated() || _session.ended(e)) return;
      // The project moved to another client, so it goes from the list too.
      if (e.code == 'NOT_FOUND') return refresh();
      _problem = e.message;
    } catch (e, stack) {
      if (outdated()) return;
      debugPrint('$e\n$stack');
      _problem = "Something went wrong and the data couldn't be loaded.";
    }
    notifyListeners();
  }

  TaskRequest _request(dynamic r) => TaskRequest.fromJson({
    ...r,
    'createdAt': _wall(r['createdAt']).toIso8601String(),
  });

  DateTime _wall(String instant) {
    final t = tz.TZDateTime.from(DateTime.parse(instant), _zone);
    return DateTime(t.year, t.month, t.day, t.hour, t.minute, t.second);
  }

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
