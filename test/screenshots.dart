import 'package:accentrix_pms/ui/confetti.dart';
import 'package:accentrix_pms/ui/login.dart';

// Renders the app's screens to PNG files for reviews and the user guide:
//   flutter test --update-goldens test/screenshots.dart
import 'dart:io';

import 'package:accentrix_pms/ui/attachments.dart';
import 'package:accentrix_pms/ui/clients.dart';
import 'package:accentrix_pms/ui/banner.dart';
import 'package:accentrix_pms/ui/create.dart';
import 'package:accentrix_pms/ui/dates.dart';
import 'package:accentrix_pms/ui/issues.dart';
import 'package:accentrix_pms/ui/projects.dart';
import 'package:accentrix_pms/ui/reminders.dart';
import 'package:accentrix_pms/ui/requests.dart';
import 'package:accentrix_pms/ui/shell.dart';
import 'package:accentrix_pms/ui/war_room.dart';
import 'package:accentrix_pms/ui/work.dart';
import 'package:accentrix_pms/data/models.dart';
import 'package:accentrix_pms/data/store.dart';
import 'package:accentrix_pms/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'client_test.dart' show startClient;
import 'app_test.dart' show FakeSession, openDeletePage, goToPage, show, start;

void main() {
  Future<PmsStore> launch(WidgetTester tester, [Size? size]) async {
    debugDisableShadows = false;
    final store = await start(tester, size: size ?? const Size(390, 844));
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = (size ?? const Size(390, 844)) * 2;
    await tester.pumpAndSettle();
    return store;
  }

  Future<void> shoot(WidgetTester tester, String name) async {
    await tester.runAsync(() async {
      for (final e in find.byType(Image).evaluate()) {
        await precacheImage((e.widget as Image).image, e);
      }
      await Future<void>.delayed(const Duration(milliseconds: 100));
    });
    await tester.pumpAndSettle();
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../build/screenshots/$name.png'),
    );
  }

  BuildContext ctx(WidgetTester tester) => tester.element(find.byType(Shell));

  void screen(
    String name,
    Future<void> Function(WidgetTester, PmsStore) go, [
    Size? size,
  ]) => testWidgets(name, (tester) async {
    final store = await launch(tester, size);
    await go(tester, store);
    await tester.pumpAndSettle();
    await shoot(tester, name);
    debugDisableShadows = true;
  });

  screen('01-home', (_, _) async {});
  screen('02-menu', (t, _) => t.tap(find.byTooltip('Open menu')));
  screen('03-my-work', (t, _) async {
    await goToPage(t, AppPage.work);
    await t.tap(find.text('Team'));
  });
  screen(
    '04-task',
    (t, _) async => open(ctx(t), const TaskPage('T-204')).ignore(),
  );
  screen('05-attachments', (t, s) async {
    s.attach(
      RecordType.task,
      'T-204',
      'demo-script.pdf',
      Uint8List.fromList(List.filled(184000, 1)),
    );
    s.attach(
      RecordType.task,
      'T-204',
      'logo.png',
      File('assets/logo.png').readAsBytesSync(),
    );
    open(ctx(t), const TaskPage('T-204')).ignore();
    await t.pumpAndSettle();
    await show(t, find.byType(AttachmentsCard));
  });
  screen(
    '06-daily-update',
    (t, _) async => open(ctx(t), const DailyUpdatePage()).ignore(),
  );
  Future<void> fill(PmsStore s) async {
    for (final (title, owner, days, status) in [
      ('Update the price list', 1, 3, TaskStatus.inProgress),
      ('Test the export with real dates', 2, 2, TaskStatus.inProgress),
      ('Collect feedback from the demo', null, null, TaskStatus.ready),
      ('Prepare the training notes', 0, 5, TaskStatus.ready),
      ('Check the new sign-in page', 2, 1, TaskStatus.needsReview),
    ]) {
      final t = await s.createTask(
        title: title,
        projectId: s.projects.first.id,
        ownerIds: [
          if (owner != null) s.people[owner].id,
          if (days == 3) s.people[3].id,
        ],
        start: days == null ? null : s.today,
        durationDays: days,
      );
      t.status = status;
    }
  }

  for (final (name, size, column) in const [
    ('33-board', Size(390, 844), 'In progress'),
    ('35-board-tablet', Size(1366, 900), null),
  ]) {
    screen(name, (t, s) async {
      await fill(s);
      await goToPage(t, AppPage.work);
      await t.tap(find.text('Team'));
      await t.tap(find.byTooltip('Show as board'));
      await t.pumpAndSettle();
      if (column != null) {
        await t.tap(find.text(column).first);
      }
    }, size);
  }
  screen('37-owners', (t, s) async {
    s.task('T-204').ownerIds = ['maya', 'theo'];
    open(ctx(t), const TaskPage('T-204'));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Change'));
    await t.tap(find.text('Change'));
  });
  testWidgets('36-confetti', (t) async {
    final store = await launch(t);
    await fill(store);
    await goToPage(t, AppPage.work);
    await t.tap(find.text('Team'));
    await t.tap(find.byTooltip('Show as board'));
    await t.pumpAndSettle();
    await t.tap(find.text('Done').first, warnIfMissed: false);
    await t.pumpAndSettle();
    t.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    showConfetti(Navigator.of(ctx(t), rootNavigator: true).overlay!);
    await t.pump();
    await t.pump(const Duration(milliseconds: 1100));
    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('../build/screenshots/36-confetti.png'),
    );
    await t.pump(const Duration(seconds: 2));
    debugDisableShadows = true;
  });
  testWidgets('34-board-drag', (t) async {
    final store = await launch(t);
    await fill(store);
    await goToPage(t, AppPage.work);
    await t.tap(find.text('Team'));
    await t.tap(find.byTooltip('Show as board'));
    await t.pumpAndSettle();
    await t.tap(find.text('In progress').first);
    await t.pumpAndSettle();
    final card = find.text(store.task('T-204').title);
    final finger = await t.startGesture(t.getCenter(card));
    await t.pump(const Duration(milliseconds: 600));
    for (var i = 0; i < 4; i++) {
      await finger.moveBy(const Offset(40, 12));
      await t.pump(const Duration(milliseconds: 100));
    }
    for (var i = 0; i < 12; i++) {
      await finger.moveBy(Offset(i.isEven ? 1 : -1, 0));
      await t.pump(const Duration(milliseconds: 50));
    }
    await finger.moveBy(const Offset(-90, 0));
    await t.pump(const Duration(milliseconds: 200));
    await finger.moveBy(const Offset(-2, 0));
    await t.pump(const Duration(milliseconds: 200));
    await shoot(t, '34-board-drag');
    await finger.up();
    await t.pumpAndSettle();
    debugDisableShadows = true;
  });
  screen('07-projects', (t, _) => goToPage(t, AppPage.projects));
  screen(
    '08-project',
    (t, s) async => open(ctx(t), ProjectPage(s.projects.first.id)).ignore(),
  );
  screen('09-timeline', (t, _) async {
    await goToPage(t, AppPage.timeline);
    await t.tap(find.text('Month'));
  });
  screen('10-clients', (t, _) => goToPage(t, AppPage.clients));
  screen(
    '11-demo',
    (t, s) async => open(ctx(t), DemoPage(s.demos.first.id)).ignore(),
  );
  screen(
    '52-demo-edit',
    (t, s) async => open(ctx(t), EditDemoPage(s.demos.first)).ignore(),
  );
  screen('54-past-demo', (t, _) async {
    open(ctx(t), const NewDemoPage()).ignore();
    await t.pumpAndSettle();
    await t.tap(find.byType(Switch));
  });
  screen(
    '55-edit-client',
    (t, s) async => open(ctx(t), EditClientPage(s.clients.first)).ignore(),
  );
  screen('53-demo-files', (t, s) async {
    open(ctx(t), DemoPage(s.demos.first.id)).ignore();
    await t.pumpAndSettle();
    await show(t, find.text('Attachments'));
  });
  screen(
    '12-outcome',
    (t, s) async => open(ctx(t), OutcomePage(s.demos.first.id)).ignore(),
  );
  screen('13-issues', (t, _) => goToPage(t, AppPage.issues));
  screen(
    '14-issue',
    (t, _) async => open(ctx(t), const IssuePage('I-031')).ignore(),
  );
  screen('15-new-issue', (t, _) async {
    open(ctx(t), const NewIssuePage()).ignore();
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).at(0), 'Export time is off');
    await t.tap(
      find.byWidgetPredicate((w) => w is DropdownButtonFormField<String>).first,
    );
    await t.pumpAndSettle();
    await t.tap(find.text('Operations Reports').last);
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).at(2), 'Export');
    await t.enterText(find.byType(TextFormField).at(3), 'Two hours behind');
    await t.pumpAndSettle();
    final severity = find.byType(DropdownButtonFormField<Severity>);
    await t.ensureVisible(severity);
    await t.tap(severity);
    await t.pumpAndSettle();
    await t.tap(find.text('High').last);
    await t.pumpAndSettle();
    await t.ensureVisible(find.byType(PersonPicker));
    await t.tap(find.byType(PersonPicker));
    await t.pumpAndSettle();
    await t.tap(find.text('Theo Lindqvist').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Check for earlier issues'));
    await t.pumpAndSettle();
    await show(t, find.text('This may have happened before'));
    FocusManager.instance.primaryFocus?.unfocus();
  });
  screen('16-reports', (t, _) => goToPage(t, AppPage.reports));
  screen(
    '17-reminders',
    (t, _) async => open(ctx(t), const RemindersPage()).ignore(),
  );
  screen(
    '18-search',
    (t, _) => t.tap(find.byTooltip('Search pages and actions')),
  );
  screen('38-projects', (t, _) => goToPage(t, AppPage.projects));
  screen(
    '39-categories',
    (t, _) async => open(ctx(t), const CategoriesPage()).ignore(),
  );
  screen(
    '40-project',
    (t, _) async => open(ctx(t), const ProjectPage('P-11')).ignore(),
  );
  screen('41-edit-project', (t, _) async {
    open(ctx(t), const ProjectPage('P-11')).ignore();
    await t.pumpAndSettle();
    await t.tap(find.text('Change client or category'));
    await t.pumpAndSettle();
    await t.tap(find.text('Fable Harbor').last);
    await t.pumpAndSettle();
    await t.tap(find.text('Juniper Lane').last);
  });
  screen('42-clients', (t, _) async {
    await goToPage(t, AppPage.clients);
    await t.tap(find.text('Clients').last);
  });
  screen(
    '43-requests',
    (t, _) async => open(ctx(t), const RequestsPage()).ignore(),
  );
  screen('44-approve', (t, _) async {
    open(ctx(t), const RequestsPage()).ignore();
    await t.pumpAndSettle();
    await t.tap(find.text('Approve'));
  });
  testWidgets('45-client', (tester) async {
    debugDisableShadows = false;
    await startClient(tester, const Size(390, 844));
    tester.view.devicePixelRatio = 2;
    tester.view.physicalSize = const Size(780, 1688);
    await tester.pumpAndSettle();
    await shoot(tester, '45-client-home');
    await tester.tap(find.text('Operations Reports'));
    await tester.pumpAndSettle();
    await shoot(tester, '46-client-project');
    await tester.tap(find.text('Request a task'));
    await tester.pumpAndSettle();
    await shoot(tester, '47-client-request');
    debugDisableShadows = true;
  });
  screen('48-war-rooms', (t, _) => goToPage(t, AppPage.rooms));
  screen('49-war-room', (t, _) async {
    open(ctx(t), const ProjectPage('P-11')).ignore();
    await t.pumpAndSettle();
    await show(t, find.text('War Room (1)'));
    await t.tap(find.text('War Room (1)'));
  });
  screen('50-mention', (t, _) async {
    open(ctx(t), const RoomPage('P-11')).ignore();
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextField), 'Done, thanks @');
  });
  screen('51-menu-unread', (t, _) => t.tap(find.byTooltip('Open menu')));
  screen('19-start-here', (t, _) => goToPage(t, AppPage.start));
  screen('20-tablet', (_, _) async {}, const Size(1280, 800));
  for (final (n, type) in ['reminder_due', 'task_blocked'].indexed) {
    testWidgets('30-notification-$n', (tester) async {
      // The second is a narrow phone.
      final store = await launch(tester, Size(n == 0 ? 390 : 360, 844));
      showBanner(
        tester.state<NavigatorState>(find.byType(Navigator).first).overlay!,
        store,
        (text: '', type: type, record: (RecordType.task, 'T-204')),
        onOpen: (_) {},
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      await shoot(tester, '30-notification-$n');
      hideBanner();
      await tester.pumpAndSettle();
      debugDisableShadows = true;
    });
  }
  testWidgets('31-delete-account', (tester) async {
    await launch(tester);
    final session = FakeSession();
    await openDeletePage(tester, session);
    await shoot(tester, '31-delete-account');
    await tester.pumpWidget(PmsMaterialApp(home: LoginPage(session)));
    await tester.pumpAndSettle();
    await shoot(tester, '32-login');
    debugDisableShadows = true;
  });
  screen('28-new-task', (t, s) async {
    open(ctx(t), NewTaskPage(projectId: s.projects.first.id)).ignore();
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField).first, 'Write the demo recap');
  });
  screen('29-dates', (t, s) async {
    open(ctx(t), ChangeDatesPage(s.task('T-204'))).ignore();
    await t.pumpAndSettle();
    await t.tap(find.byType(DaysPicker));
    await t.pumpAndSettle();
    await t.tap(find.text('5 days').last);
    await t.pumpAndSettle();
    await t.tap(find.text('See what moves'));
  });
  for (final (name, size) in const [
    ('closed', Size(466, 678)),
    ('open', Size(626, 890)),
  ]) {
    screen('25-fold-$name-home', (_, _) async {}, size);
    screen('26-fold-$name-work', (t, _) async {
      await goToPage(t, AppPage.work);
      await t.tap(find.text('Team'));
    }, size);
    screen(
      '27-fold-$name-task',
      (t, _) async => open(ctx(t), const TaskPage('T-204')).ignore(),
      size,
    );
  }
}
