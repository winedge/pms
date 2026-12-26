import 'dart:convert';
import 'dart:io';

import 'package:accentrix_pms/data/models.dart';
import 'package:accentrix_pms/data/store.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

void main() {
  late PmsStore store;
  setUp(() => store = sampleStore());

  test('due dates match the sample data', () {
    final json = jsonDecode(File('assets/sample.json').readAsStringSync());
    for (final t in json['tasks']) {
      final due = t['due'] == null ? null : DateTime.parse(t['due']);
      expect(store.dueOf(store.task(t['id'])), due, reason: t['id']);
    }
  });

  test('a task moves behind the one it depends on, and skips weekends', () {
    // Fri 1 Jan for 2 working days ends Mon 4 Jan, so T-207 lands on Tue 5 Jan.
    store.schedule(store.task('T-204'), DateTime(2027, 1, 1), 2);
    expect(store.dueOf(store.task('T-204')), DateTime(2027, 1, 4));
    expect(store.dueOf(store.task('T-207')), DateTime(2027, 1, 5));
  });

  test('a missing input upstream leaves the date unset', () {
    store.task('T-204').start = null;
    expect(store.dueOf(store.task('T-207')), isNull);
  });

  test('home counts match the sample data', () {
    expect(store.openTasks.length, 4);
    expect(store.attention.map((t) => t.id), ['T-198', 'T-211']);
    expect(store.nextMove?.id, 'T-204');
    expect(store.dueReminderCount, 2);
  });

  test('only the allowed status steps are accepted', () {
    final t = store.task('T-207');
    expect(t.status, TaskStatus.ready);
    expect(() => store.setStatus(t, TaskStatus.done), throwsArgumentError);
    expect(t.status, TaskStatus.ready);
    store.setStatus(t, TaskStatus.inProgress);
    expect(() => store.setStatus(t, TaskStatus.done), throwsArgumentError);
    store.setStatus(t, TaskStatus.done, note: 'Recap sent');
    expect(t.status, TaskStatus.done);
    expect(t.next, isEmpty);
    expect(
      () => store.setStatus(t, TaskStatus.inProgress, note: 'Reopen'),
      throwsArgumentError,
    );
  });

  test('repeat check needs the same client and the same product', () {
    const same = 'daily EXPORT, shows the wrong time-zone!';
    expect(store.similarIssues(same, 'P-12', '').single.id, 'I-031');
    for (final (client, product) in [('C-02', 'Portal'), ('C-01', 'Reports')]) {
      store.projects.add(
        Project.fromJson({
          'id': 'P-$client',
          'name': 'Other',
          'clientId': client,
          'ownerId': 'maya',
          'product': product,
        }),
      );
      expect(store.similarIssues(same, 'P-$client', 'Export'), isEmpty);
    }
  });

  test('repeat check also suggests similar titles', () {
    const title = 'Export times are wrong again';
    expect(store.similarIssues(title, 'P-12', 'export').single.id, 'I-031');
    expect(store.similarIssues(title, 'P-11', 'export'), isEmpty);
    expect(store.similarIssues('Login button', 'P-12', 'Login'), isEmpty);
  });

  test(
    'a linked repeat stays separate and leaves the old issue unchanged',
    () async {
      final check = await store.checkRepeats(
        title: 'Export times are wrong again',
        projectId: 'P-12',
        product: 'Reports',
        component: 'Export',
      );
      final made = await store.createIssue(
        check: check,
        product: 'Reports',
        title: 'Export times are wrong again',
        projectId: 'P-12',
        component: 'Export',
        description: 'Two hours behind',
        severity: Severity.high,
        assigneeId: 'theo',
        linkTo: 'I-031',
      );
      expect(made.id, 'I-032');
      expect(made.relatedIssueIds, ['I-031']);
      expect(store.issue('I-031').resolved, isTrue);
      expect(store.issue('I-031').relatedIssueIds, isEmpty);
    },
  );

  test('a demo needs a follow-up task or a reason', () async {
    final demo = store.demos.first;
    expect(() => store.completeDemo(demo, 'Done'), throwsArgumentError);
    await store.completeDemo(
      demo,
      'Done',
      followUp: FollowUp('Send the recap', 'theo', DateTime(2027, 1, 4), 2),
    );
    expect(demo.status, DemoStatus.completed);
    final task = store.task(demo.followUpTaskId!);
    expect((task.title, task.ownerIds.single), ('Send the recap', 'theo'));
    expect(store.dueOf(task), DateTime(2027, 1, 5));
  });

  test('a moved demo keeps the first record and links the new one', () async {
    final first = store.demos.first;
    final date = first.startsAt;
    expect(
      () => store.rescheduleDemo(first, DateTime(2027, 1, 5, 11), ' '),
      throwsArgumentError,
    );
    expect(first.isScheduled, isTrue);
    final moved = await store.rescheduleDemo(
      first,
      DateTime(2027, 1, 5, 11),
      'Sick',
    );
    expect(first.startsAt, date);
    expect(first.status, DemoStatus.rescheduled);
    expect(moved.rescheduledFromId, first.id);
    expect(moved.checklist.any((c) => c.done), isFalse);
    expect(store.upcomingDemos, [moved]);
  });

  test('a canceled or missed demo needs its reason', () {
    final d = store.demos.first;
    expect(() => store.cancelDemo(d, ''), throwsArgumentError);
    expect(() => store.markNoShow(d, 'Client', ''), throwsArgumentError);
    expect(d.isScheduled, isTrue);
    store.markNoShow(d, 'Client', 'Offer a new time');
    expect(d.status, DemoStatus.noShow);
  });

  test('issue search covers ID, title, component, product and project', () {
    for (final q in [
      'i-031',
      'time zone',
      'EXPORT reports',
      'operations',
      '',
    ]) {
      expect(store.searchIssues(q).single.id, 'I-031', reason: q);
    }
    expect(store.searchIssues('export portal'), isEmpty);
  });

  test('snoozed reminders come back when their time passes', () {
    final r = store.reminderFor('T-204')!;
    store.snooze(r, store.now.add(const Duration(hours: 1)));
    expect(store.isDue(r), isFalse);
    store.snooze(r, store.now.subtract(const Duration(minutes: 1)));
    expect(store.isDue(r), isTrue);
    store.setStatus(store.task('T-204'), TaskStatus.done, note: 'Approved');
    expect(store.isDue(r), isFalse);
  });
}
