import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:accentrix_pms/api/client.dart';
import 'package:accentrix_pms/data/client_store.dart';
import 'package:accentrix_pms/data/live_store.dart';
import 'package:accentrix_pms/data/models.dart';
import 'package:accentrix_pms/data/session.dart';
import 'package:accentrix_pms/main.dart';
import 'package:accentrix_pms/ui/home.dart';
import 'package:accentrix_pms/ui/login.dart';
import 'package:accentrix_pms/ui/shell.dart';
import 'package:accentrix_pms/ui/work.dart';
import 'package:accentrix_pms/ui/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// Checks sign-in against the local server with its made-up test account.
/// Start the server first, then run: flutter test test/live_api.dart
void main() {
  final api = Uri.parse('http://127.0.0.1:4300/api/v1');

  test('signs in, renews, reads /me and signs out', () async {
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});
    final logins = File('../server/.data/test-logins.txt').readAsStringSync();
    final password = RegExp(r'password:\s*(\S+)').firstMatch(logins)!.group(1)!;

    final first = Session(ApiClient(api));
    await expectLater(
      first.signIn('maya@example.test', '${password}x'),
      throwsA(isA<ApiException>()),
    );
    await first.signIn('maya@example.test', password);
    expect(first.me!.email, 'maya@example.test');

    final reopened = Session(ApiClient(api));
    await reopened.restore();
    expect(reopened.state, SessionState.signedIn);
    final tasks = await reopened.api.request('GET', '/tasks?limit=5');
    expect(tasks['items'], isNotEmpty);
    // ignore: avoid_print
    print('role ${reopened.me!.role}, task fields ${tasks['items'][0].keys}');

    final token = await const FlutterSecureStorage().read(key: 'refresh_token');
    await reopened.signOut();
    FlutterSecureStorage.setMockInitialValues({'refresh_token': token!});
    final after = Session(ApiClient(api));
    await after.restore();
    expect(after.state, SessionState.signedOut);
  });

  // Needs leaver@example.test, which the check deletes. The backend can add it.
  test('deleting an account', () async {
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});
    final logins = File('../server/.data/test-logins.txt').readAsStringSync();
    final password = RegExp(r'password:\s*(\S+)').firstMatch(logins)!.group(1)!;
    Matcher refused(String code) =>
        throwsA(isA<ApiException>().having((e) => e.code, 'code', code));

    final maya = Session(ApiClient(api));
    await maya.signIn('maya@example.test', password);
    final store = LiveStore(maya);
    await store.refresh();
    Task task() => store.tasks.singleWhere((t) => t.code == 'T-227');
    expect(task().ownerIds, isNot(contains(maya.me!.id)));

    FlutterSecureStorage.setMockInitialValues({});
    final leaver = Session(ApiClient(api));
    await leaver.signIn('leaver@example.test', password);
    final id = leaver.me!.id;
    expect(task().ownerIds, [id]);
    const storage = FlutterSecureStorage();
    final token = await storage.read(key: 'refresh_token');
    await expectLater(
      leaver.deleteAccount('${password}x'),
      refused('INVALID_CREDENTIALS'),
    );
    expect(leaver.state, SessionState.signedIn);
    await leaver.api.request('GET', '/me');

    await leaver.deleteAccount(password);
    expect(leaver.state, SessionState.signedOut);
    expect(await storage.read(key: 'refresh_token'), isNull);

    // Neither the old session nor the password works any more.
    await storage.write(key: 'refresh_token', value: token);
    final old = Session(ApiClient(api));
    await old.restore();
    expect(old.state, SessionState.signedOut);
    await expectLater(
      Session(ApiClient(api)).signIn('leaver@example.test', password),
      refused('INVALID_CREDENTIALS'),
    );

    await store.refresh();
    expect(store.problem, isNull);
    expect(task().ownerIds, [maya.me!.id]);
  });

  test('comments on a demo', () async {
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});
    final logins = File('../server/.data/test-logins.txt').readAsStringSync();
    final password = RegExp(r'password:\s*(\S+)').firstMatch(logins)!.group(1)!;
    final session = Session(ApiClient(api));
    await session.signIn('maya@example.test', password);
    final store = LiveStore(session);
    await store.refresh();
    final demo = store.demos.firstWhere((d) => d.allows('edit'));
    final text = 'App check ${DateTime.now().toIso8601String()}';
    await store.addComment(RecordType.demo, demo.id, text, internal: true);

    final again = LiveStore(session);
    await again.refresh();
    again.openRecord(RecordType.demo, demo.id);
    for (var i = 0; i < 50 && again.commentsOn(demo.id).isEmpty; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
    }
    expect(again.commentsOn(demo.id).map((c) => c.text), contains(text));
  });

  test(
    'a late sign-out ends the session, and a finished task is readable',
    () async {
      HttpOverrides.global = null;
      FlutterSecureStorage.setMockInitialValues({});
      const storage = FlutterSecureStorage();
      final logins = File('../server/.data/test-logins.txt').readAsStringSync();
      final password = RegExp(r'password:\s*(\S+)')
          .firstMatch(logins)!
          .group(1)!;
      final session = Session(ApiClient(api));
      await session.signIn('asha@example.test', password);
      final store = LiveStore(session);
      await store.refresh();

      final project = store.projects.firstWhere((p) => p.allows('contribute'));
      final mark = 'App check ${DateTime.now().toIso8601String()}';
      final made = await store.createTask(
        title: mark,
        projectId: project.id,
        ownerIds: [store.me.id],
        nextAction: 'Check it',
      );
      Task now() => store.tasks.firstWhere((t) => t.id == made.id);
      await store.attach(
        RecordType.task,
        made.id,
        'check.txt',
        Uint8List.fromList('App check'.codeUnits),
      );
      await store.setStatus(now(), TaskStatus.ready);
      await store.setStatus(now(), TaskStatus.inProgress);
      await store.setStatus(now(), TaskStatus.done, note: mark);
      await store.addUpdate(
        DailyUpdate(
          authorId: store.me.id,
          taskId: made.id,
          completed: mark,
          progress: '',
          blockers: '',
          nextAction: '',
          at: store.now,
          timeZone: store.timeZone,
        ),
      );
      await store.refreshRecord(RecordType.task, made.id);
      expect(store.problem, isNull);
      expect(now().next, isEmpty);
      final file = store.attachmentsFor(made.id).single;
      expect(file.notScanned, isTrue);
      expect(await store.download(file), 'App check'.codeUnits);
      final closed = throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'RECORD_CLOSED'),
      );
      await expectLater(
        store.addComment(RecordType.task, made.id, mark, internal: true),
        closed,
      );
      await expectLater(
        store.attach(
          RecordType.task,
          made.id,
          'b.txt',
          Uint8List.fromList([65]),
        ),
        closed,
      );
      await expectLater(store.removeAttachment(file), closed);
      await expectLater(
        store.setStatus(now(), TaskStatus.inProgress, note: mark),
        closed,
      );
      expect(store.attachmentsFor(made.id), hasLength(1));

      // The phone was offline at sign-out: only the saved token is left.
      final token = await storage.read(key: 'refresh_token');
      FlutterSecureStorage.setMockInitialValues({'signed_out_token': token!});
      await ApiClient(api).endSignedOut();
      expect(await storage.read(key: 'signed_out_token'), isNull);
      await expectLater(
        session.api.request('GET', '/me'),
        throwsA(isA<ApiException>()),
      );
    },
  );

  test('each page reloads only its own part', () async {
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});
    final logins = File('../server/.data/test-logins.txt').readAsStringSync();
    final password = RegExp(r'password:\s*(\S+)').firstMatch(logins)!.group(1)!;
    final session = Session(ApiClient(api));
    await session.signIn('maya@example.test', password);
    final mine = LiveStore(session), other = LiveStore(session);
    await mine.refresh();
    await other.refresh();
    List<Set<String>> seen(LiveStore s) => [
      {for (final p in s.projects) p.id},
      {for (final t in s.tasks) t.id},
      {for (final d in s.demos) d.id},
      {for (final i in s.issues) i.id},
    ];
    final all = seen(mine);
    final task = mine.tasks.firstWhere((t) => t.allows('edit'));

    final text = 'App check ${DateTime.now().toIso8601String()}';
    await other.addComment(RecordType.task, task.id, text, internal: true);
    await mine.refreshRecord(RecordType.task, task.id);
    expect(mine.commentsOn(task.id).map((c) => c.text), contains(text));

    await mine.refreshRecord(RecordType.issue, mine.issues.first.id);
    await mine.refreshRecord(RecordType.demo, mine.demos.first.id);
    await mine.refreshTimeline();
    await mine.refreshTasks();
    await mine.refreshProjects();
    await mine.refreshProject(task.projectId);
    expect(mine.problem, isNull);
    expect(seen(mine), all);
  });

  test('categories, clients, client logins and task requests', () async {
    HttpOverrides.global = null;
    final logins = File('../server/.data/test-logins.txt').readAsStringSync();
    final password = RegExp(r'password:\s*(\S+)').firstMatch(logins)!.group(1)!;
    Future<Session> signIn(String name) async {
      FlutterSecureStorage.setMockInitialValues({});
      final session = Session(ApiClient(api));
      await session.signIn('$name@example.test', password);
      return session;
    }

    Matcher refused(String code) =>
        throwsA(isA<ApiException>().having((e) => e.code, 'code', code));
    final mark = 'App check ${DateTime.now().toIso8601String()}';

    final asha = LiveStore(await signIn('asha'));
    await asha.refresh();
    expect(asha.problem, isNull);
    expect(asha.isAdmin, isTrue);

    // A project with a new category, then another client.
    await asha.addCategory(mark);
    Category category() =>
        asha.categories.singleWhere((c) => c.name.startsWith(mark));
    await expectLater(asha.addCategory(mark), refused('VALIDATION_FAILED'));
    await asha.renameCategory(category(), '$mark 2');
    final made = await asha.createProject(
      name: mark,
      outcome: 'Checked',
      clientId: null,
      leadId: asha.me.id,
      categoryId: category().id,
    );
    Project project() => asha.project(made.id);
    expect(project().categoryId, category().id);
    expect(project().allows('assignClient'), isTrue);
    final juniper = asha.clients.singleWhere((c) => c.name == 'Juniper Lane');
    await asha.editProject(
      project(),
      categoryId: category().id,
      clientId: juniper.id,
    );
    expect(project().clientId, juniper.id);
    await expectLater(
      asha.editProject(made, categoryId: null, clientId: juniper.id),
      refused('VERSION_CONFLICT'),
    );
    await asha.refresh();
    expect(category().projectCount, 1);
    await asha.removeCategory(category());
    await asha.refresh();
    expect(project().categoryId, isNull);
    expect(asha.categories.where((c) => c.name.startsWith(mark)), isEmpty);

    // A client's name, there and back.
    Client client() => asha.clients.singleWhere((c) => c.id == juniper.id);
    expect(client().allows('edit'), isTrue);
    final had = (client().contactName, client().contactPhone);
    await asha.editClient(
      client(),
      name: mark,
      contactName: 'Rosa',
      contactPhone: '+91 98765 43210',
    );
    expect(client().contactPhone, '+91 98765 43210');
    expect(client().name, mark);
    await asha.editClient(
      client(),
      name: juniper.name,
      contactName: had.$1,
      contactPhone: had.$2,
    );

    // What the client sees and asks for.
    final danaSession = await signIn('dana');
    final dana = ClientStore(danaSession);
    await dana.refresh();
    expect(dana.problem, isNull);
    expect(dana.workspaceName, juniper.name);
    expect(dana.own.map((p) => p.id), contains(made.id));
    for (final path in ['/projects', '/clients', '/people', '/task-requests']) {
      await expectLater(
        danaSession.api.request('GET', path),
        refused('FORBIDDEN'),
        reason: path,
      );
    }
    for (final p in [...dana.own]) {
      await dana.refreshProject(p.id);
      expect(dana.problem, isNull);
    }
    final shown = dana.own.firstWhere((p) => p.tasks.isNotEmpty);
    await dana.refreshComments(RecordType.task, shown.tasks.first.id);
    expect(dana.problem, isNull);
    expect(dana.commentsFor(shown.tasks.first.id), isNotNull);

    await dana.askForTask(made.id, '$mark yes', 'With details');
    await dana.askForTask(made.id, '$mark no', null);
    await asha.refresh();
    TaskRequest request(String end) =>
        asha.requests.singleWhere((r) => r.title == '$mark $end');
    await asha.approveRequest(request('yes'), [asha.me.id]);
    expect(request('yes').status, RequestStatus.approved);
    await asha.declineRequest(request('no'), 'Not now');
    await asha.refresh();
    final task = asha.tasks.singleWhere((t) => t.title == '$mark yes');
    expect(task.status, TaskStatus.draft);
    expect(task.ownerIds, [asha.me.id]);
    await dana.refresh();
    expect(
      dana.requests.singleWhere((r) => r.title == '$mark no').reason,
      'Not now',
    );
    expect(
      dana.requests.singleWhere((r) => r.title == '$mark yes').status,
      RequestStatus.approved,
    );
  });

  test('war rooms', () async {
    HttpOverrides.global = null;
    final logins = File('../server/.data/test-logins.txt').readAsStringSync();
    final password = RegExp(r'password:\s*(\S+)').firstMatch(logins)!.group(1)!;
    Future<Session> signIn(String name) async {
      FlutterSecureStorage.setMockInitialValues({});
      final session = Session(ApiClient(api));
      await session.signIn('$name@example.test', password);
      return session;
    }

    Matcher refused(String code) =>
        throwsA(isA<ApiException>().having((e) => e.code, 'code', code));
    final mark = 'App check ${DateTime.now().toIso8601String()}';

    final theo = LiveStore(await signIn('theo'));
    final jonas = LiveStore(await signIn('jonas'));
    await theo.refresh();
    await jonas.refresh();
    expect((theo.problem, jonas.problem), (null, null));
    expect(theo.warRooms, isTrue);
    final id = theo.projects.singleWhere((p) => p.code == 'P-012').id;
    final task = theo.tasks.firstWhere((t) => t.projectId == id);

    // Theo mentions Jonas and names a task.
    final room = await theo.loadRoom(id);
    expect(room.allows('post'), isTrue);
    expect(room.people.map((p) => p.id), contains(jonas.me.id));
    expect(room.people.map((p) => p.id), isNot(contains(theo.me.id)));
    final before = (await theo.roomMessages(id)).$1.lastOrNull?.number ?? 0;
    final text = '$mark @${jonas.me.name} see ${task.code} and T-99999';
    await theo.sendToRoom(id, text, [jonas.me.id]);

    await jonas.refreshRooms();
    Room seen() => jonas.rooms.singleWhere((r) => r.id == id);
    expect(seen().unread, greaterThan(0));
    expect(seen().mentioned, isTrue);
    expect(seen().last!.text, text);
    final (fresh, more) = await jonas.roomMessages(id, after: before);
    expect((fresh.length, more), (1, false));
    final message = fresh.single;
    expect(message.number, before + 1);
    expect(message.text, text);
    expect(message.mentions.single.id, jonas.me.id);
    expect(message.links.single.code, task.code);
    expect(message.links.single.id, task.id);
    expect(message.at.difference(jonas.now).inMinutes.abs(), lessThan(3));

    await jonas.markRoomRead(id, message.number);
    await jonas.refreshRooms();
    expect((seen().unread, seen().mentioned), (0, false));
    await expectLater(
      theo.sendToRoom(id, '$mark @Nobody', [
        '00000000-0000-4000-8000-000000000000',
      ]),
      refused('VALIDATION_FAILED'),
    );

    // A finished project: paging, and no new messages.
    final asha = LiveStore(await signIn('asha'));
    await asha.refresh();
    expect(asha.problem, isNull);
    final old = asha.projects.singleWhere((p) => p.code == 'P-047').id;
    expect((await asha.loadRoom(old)).allows('post'), isFalse);
    var (page, older) = await asha.roomMessages(old);
    expect(older, isTrue);
    final numbers = [for (final m in page) m.number];
    while (older) {
      (page, older) = await asha.roomMessages(old, before: numbers.first);
      numbers.insertAll(0, [for (final m in page) m.number]);
    }
    expect(numbers, [for (var n = 1; n <= numbers.length; n++) n]);
    expect(numbers.length, greaterThan(50));
    await expectLater(
      asha.sendToRoom(old, mark, const []),
      refused('RECORD_CLOSED'),
    );

    // Read-only people and clients have no rooms.
    for (final name in ['sam', 'dana']) {
      final session = await signIn(name);
      expect(session.me!.warRooms, isFalse, reason: name);
      for (final path in [
        '/war-rooms',
        '/projects/$id/war-room',
        '/projects/$id/messages',
      ]) {
        await expectLater(
          session.api.request('GET', path),
          throwsA(
            isA<ApiException>().having(
              (e) => e.code,
              'code',
              anyOf('FORBIDDEN', 'NOT_FOUND'),
            ),
          ),
          reason: '$name $path',
        );
      }
      if (name == 'sam') {
        final store = LiveStore(session);
        await store.refresh();
        expect((store.problem, store.rooms.length), (null, 0));
      }
    }
  });

  test('every kind of change reaches the server', () async {
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});
    final logins = File('../server/.data/test-logins.txt').readAsStringSync();
    final password = RegExp(r'password:\s*(\S+)').firstMatch(logins)!.group(1)!;
    Future<LiveStore> signIn(String name) async {
      final session = Session(ApiClient(api));
      await session.signIn('$name@example.test', password);
      final store = LiveStore(session);
      await store.refresh();
      expect(store.problem, isNull);
      return store;
    }

    final maya = await signIn('maya');
    expect(maya.projects, isNotEmpty);
    expect(maya.timeZone, 'Asia/Kolkata');
    // 05:00 UTC is 10:30 in India.
    expect(
      maya.demos.where((d) => d.code == 'D-032').single.startsAt,
      DateTime(2026, 12, 30, 10, 30),
    );
    final mark = 'App check ${DateTime.now().toIso8601String()}';
    final task = maya.tasks.firstWhere(
      (t) =>
          t.ownerIds.contains(maya.me.id) && t.status == TaskStatus.inProgress,
    );

    // Status, there and back.
    Task now() => maya.task(task.id);
    await maya.setStatus(now(), TaskStatus.blocked, note: mark);
    expect(now().status, TaskStatus.blocked);
    await maya.setStatus(now(), TaskStatus.inProgress, note: 'Cleared');
    expect(now().status, TaskStatus.inProgress);

    // A stale version is refused with a message.
    await expectLater(
      maya.setStatus(task, TaskStatus.blocked, note: mark),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'VERSION_CONFLICT'),
      ),
    );

    // Daily update, reminder and file.
    await maya.addUpdate(
      DailyUpdate(
        authorId: maya.me.id,
        taskId: task.id,
        completed: mark,
        progress: '',
        blockers: '',
        nextAction: '',
        at: maya.now,
        timeZone: maya.timeZone,
      ),
    );
    final at = maya.today.add(const Duration(days: 2, hours: 9));
    final old = maya.reminderFor(task.id);
    old == null
        ? await maya.setReminder(now(), at)
        : await maya.snooze(old, at);
    expect(maya.reminderFor(task.id)!.at, at);
    await maya.attach(
      RecordType.task,
      task.id,
      'app check & notes.txt',
      utf8.encode(mark),
    );
    maya.openRecord(RecordType.task, task.id);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(maya.problem, isNull);
    expect(maya.updates.map((u) => u.completed), contains(mark));
    expect(maya.activity.map((a) => a.text), contains(contains(mark)));
    final file = maya.attachments.firstWhere(
      (a) => a.name == 'app check & notes.txt',
    );
    expect(utf8.decode(await maya.download(file)), mark);
    await maya.removeAttachment(file);
    expect(maya.attachments.where((a) => a.id == file.id), isEmpty);

    // Issue: check, create, comment, resolve; another person verifies.
    final reports = maya.issues.firstWhere((i) => i.code == 'I-031');
    final check = await maya.checkRepeats(
      title: reports.title,
      projectId: reports.projectId,
      product: reports.product,
      component: reports.component,
    );
    expect(check.matches.map((i) => i.code), contains('I-031'));
    maya.assignableIn(reports.projectId);
    await Future<void>.delayed(const Duration(milliseconds: 500));
    final issue = await maya.createIssue(
      check: check,
      title: reports.title,
      projectId: reports.projectId,
      product: reports.product,
      component: reports.component,
      description: mark,
      severity: Severity.low,
      assigneeId: maya.assignableIn(reports.projectId).first.id,
      linkTo: reports.id,
    );
    expect(issue.relatedIssueIds, contains(reports.id));
    await maya.addComment(RecordType.issue, issue.id, mark, internal: true);
    await maya.resolveIssue(maya.issue(issue.id), 'Fixed');
    expect(maya.issue(issue.id).allows('verify'), isFalse);
    final asha = await signIn('asha');
    await asha.verifyIssue(asha.issue(issue.id));
    expect(asha.issue(issue.id).resolutionVerified, isTrue);

    // Hours: the person who logged them can't review them, someone else can.
    await maya.logEffort(
      RecordType.issue,
      issue.id,
      hours: 1.5,
      note: mark,
      workType: 'Bug fix',
      component: issue.component,
      product: issue.product,
      size: WorkSize.small,
    );
    expect(maya.effortOn(issue.id).single.canReview, isFalse);
    asha.openRecord(RecordType.issue, issue.id);
    await Future<void>.delayed(const Duration(seconds: 1));
    final hours = asha.effortOn(issue.id).single;
    expect(hours.canReview, isTrue);
    await asha.reviewEffort(hours, accept: true, reason: 'Matches the work');
    expect(asha.effortOn(issue.id).single.status, EffortStatus.verified);

    // Demo: tick an item, then move it and complete one that has started.
    Demo demo(String code) => asha.demos.firstWhere((d) => d.code == code);
    final booking = demo('D-032');
    if (booking.isScheduled) {
      final before = booking.checklist.last.done;
      await asha.toggleCheck(booking, booking.checklist.last);
      expect(demo('D-032').checklist.last.done, !before);
      await asha.toggleCheck(demo('D-032'), demo('D-032').checklist.last);
      final old = demo('D-032');
      expect(old.allows('complete'), old.startsAt.isBefore(asha.now));
      Future<void> edit(Demo d, List<String> agenda) => asha.editDemo(
        d,
        agenda: agenda,
        attendees: d.attendees,
        clientNotes: d.clientNotes,
        internalNotes: d.internalNotes,
      );
      await edit(old, [...old.agenda, mark]);
      expect(demo('D-032').agenda.last, mark);
      await expectLater(edit(old, [mark]), throwsA(isA<ApiException>()));
      await edit(demo('D-032'), old.agenda);
      await asha.attach(
        RecordType.demo,
        old.id,
        'check.txt',
        Uint8List.fromList(utf8.encode(mark)),
      );
      final file = asha.attachmentsFor(old.id).first;
      expect(utf8.decode(await asha.download(file)), mark);
      await asha.removeAttachment(file);
    }
    final started = demo('D-033');
    if (started.isScheduled) {
      await asha.completeDemo(
        started,
        mark,
        decisions: [Decision('Go ahead', asha.me.id, asha.today)],
        followUp: FollowUp(
          'Send the recap',
          asha.me.id,
          asha.today.add(const Duration(days: 1)),
          2,
        ),
      );
      await asha.refresh();
      final next = asha.task(demo('D-033').followUpTaskId!);
      expect(asha.dueOf(next), isNotNull);
    }

    // A lead creates a project, a task and a demo.
    final leads = await maya.possibleLeads();
    expect(leads.map((p) => p.id), contains(maya.me.id));
    final project = await maya.createProject(
      name: mark,
      outcome: 'The create forms work',
      clientId: maya.clients.first.id,
      leadId: maya.me.id,
      start: maya.today,
    );
    expect(project.canAddDemo, isTrue);
    final made = await maya.createTask(
      title: mark,
      projectId: project.id,
      ownerIds: [maya.me.id],
      nextAction: 'Check it',
      start: maya.today.add(const Duration(days: 1)),
      durationDays: 2,
    );
    expect(made.status, TaskStatus.draft);
    expect(maya.dueOf(made), isNotNull);
    final starts = maya.today.add(const Duration(days: 2, hours: 9));
    final planned = await maya.createDemo(
      title: mark,
      projectId: project.id,
      ownerId: maya.me.id,
      startsAt: starts,
      minutes: 30,
      agenda: ['Look around'],
      clientPeople: ['Rosa'],
      teamPeople: ['Maya'],
      checklist: ['Staging is up'],
    );
    expect(planned.startsAt, starts);

    // Only an admin may add a demo from the past.
    Future<Demo> past(LiveStore by) => by.createDemo(
      title: mark,
      projectId: project.id,
      ownerId: maya.me.id,
      startsAt: maya.today.subtract(const Duration(days: 3)),
      minutes: 30,
      agenda: ['Look back'],
      clientPeople: ['Rosa'],
      alreadyHeld: true,
    );
    await expectLater(
      past(maya),
      throwsA(isA<ApiException>().having((e) => e.code, 'code', 'FORBIDDEN')),
    );
    await asha.refresh();
    expect((asha.isAdmin, maya.isAdmin), (true, false));
    expect((await past(asha)).isScheduled, isTrue);
    final due = maya.dueOf(maya.task(made.id));
    final preview = await maya.previewDates(
      maya.task(made.id),
      maya.today.add(const Duration(days: 1)),
      5,
    );
    expect(preview.canApply, isTrue);
    expect(preview.moves.single.before, due);
    await maya.applyDates(preview);
    expect(maya.dueOf(maya.task(made.id)), preview.moves.single.after);
    await expectLater(
      maya.applyDates(preview),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'PREVIEW_STALE'),
      ),
    );
    await maya.addComment(RecordType.task, made.id, mark, internal: true);
    expect(maya.commentsOn(made.id).single.text, mark);
    final both = [maya.me.id, asha.me.id];
    final outdated = maya.task(made.id);
    await maya.reassign(maya.task(made.id), both, 'Asha knows this');
    expect(maya.task(made.id).ownerIds, both);
    await asha.refresh();
    expect(asha.task(made.id).ownerIds, both);
    // Any owner may move it, and an outdated list can't replace a newer one.
    expect(asha.task(made.id).next, contains(TaskStatus.ready));
    await expectLater(
      maya.reassign(outdated, [maya.me.id], 'Outdated'),
      throwsA(
        isA<ApiException>().having((e) => e.code, 'code', 'VERSION_CONFLICT'),
      ),
    );
    expect(maya.task(made.id).ownerIds, both);
    await maya.reassign(maya.task(made.id), [asha.me.id], 'Maya is away');
    expect(maya.task(made.id).ownerIds, [asha.me.id]);
    maya.openRecord(RecordType.task, made.id);
    await Future<void>.delayed(const Duration(seconds: 1));
    expect(
      maya.activity.where((a) => a.recordId == made.id).map((a) => a.text),
      containsAll([
        'Added as owner: ${asha.me.name}: Asha knows this',
        'Removed as owner: ${maya.me.name}: Maya is away',
      ]),
    );
    await maya.refresh();
    expect(maya.problem, isNull);
    expect(maya.demos.where((d) => d.id == planned.id), hasLength(1));

    // Someone who can only read sees no way to change things.
    final reader = await signIn('sam');
    expect(reader.me.role, 'readonly');
    expect(reader.canCreateProjects, isFalse);
    expect(reader.projects.any((p) => p.allows('contribute')), isFalse);
    expect(reader.tasks.any((t) => t.allows('edit')), isFalse);
    expect(reader.tasks.expand((t) => t.next), isEmpty);
    if (reader.tasks.firstOrNull case final t?) {
      reader.openRecord(RecordType.task, t.id);
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(reader.problem, isNull);
    }
    // ignore: avoid_print
    print(
      'maya ${maya.tasks.length} tasks, asha ${asha.tasks.length}, '
      'sam ${reader.tasks.length}',
    );
  });

  testWidgets('the whole app, from sign-in to sign-out', (tester) async {
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.view.reset);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    final logins = File('../server/.data/test-logins.txt').readAsStringSync();
    final password = RegExp(r'password:\s*(\S+)').firstMatch(logins)!.group(1)!;
    final session = Session(ApiClient(api));
    Future<void> until(Finder f) async {
      for (var i = 0; i < 100 && f.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 50)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        f,
        findsWidgets,
        reason:
            'On screen: ${tester.widgetList<Text>(find.byType(Text)).map((t) => t.data).join(' | ')}',
      );
      await tester.pumpAndSettle();
    }

    Future<void> picture(String name) async {
      await tester.runAsync(
        () => precacheImage(
          const AssetImage('assets/logo.png'),
          tester.element(find.byType(Scaffold).first),
        ),
      );
      await tester.pumpAndSettle();
      await expectLater(
        find.byType(PmsApp),
        matchesGoldenFile('../build/screenshots/$name.png'),
      );
    }

    await tester.pumpWidget(PmsApp(session: session));
    session.restore();
    await until(find.text('Welcome back'));
    await tester.enterText(
      find.byType(TextFormField).first,
      'maya@example.test',
    );
    await tester.enterText(find.byType(TextFormField).last, password);
    await tester.tap(find.text('Sign in'));
    await until(find.textContaining(', Maya.'));
    expect(find.text('Sample data'), findsNothing);
    await picture('22-live-home');

    final context = tester.element(find.byType(HomePage));
    goTo(context, AppPage.work);
    await until(find.byType(TaskCard));
    await tester.tap(find.byType(TaskCard).first);
    await until(find.textContaining('NEXT ACTION'));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(seconds: 1)),
    );
    await tester.pumpAndSettle();
    await picture('23-live-task');
    await tester.scrollUntilVisible(
      find.text('Changes'),
      300,
      scrollable: find
          .descendant(
            of: find.byType(TaskPage),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('Cleared'), findsWidgets);
    await picture('24-live-task-history');

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Signed in as Maya Rao'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sign out'));
    await until(find.text('Welcome back'));
    expect(find.byType(TaskCard), findsNothing);
    expect(session.me, isNull);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 500)),
    );
    // Lets the idle connections close.
    await tester.pump(const Duration(seconds: 30));
  });

  testWidgets('sign-in page picture', (tester) async {
    tester.view.physicalSize = const Size(780, 1688);
    tester.view.devicePixelRatio = 2;
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAllTestValues);
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: buildTheme(),
        home: LoginPage(Session(ApiClient(api))),
      ),
    );
    await tester.runAsync(
      () => precacheImage(
        const AssetImage('assets/logo.png'),
        tester.element(find.byType(LoginPage)),
      ),
    );
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(LoginPage),
      matchesGoldenFile('../build/screenshots/21-login.png'),
    );
  });
}
