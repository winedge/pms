import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:accentrix_pms/brand.dart';
import 'package:accentrix_pms/ui/attachments.dart';
import 'package:accentrix_pms/ui/board.dart';
import 'package:accentrix_pms/ui/clients.dart';
import 'package:accentrix_pms/ui/comments.dart';
import 'package:accentrix_pms/ui/confetti.dart';
import 'package:accentrix_pms/ui/login.dart';
import 'package:accentrix_pms/data/session.dart';
import 'package:accentrix_pms/api/client.dart';
import 'package:accentrix_pms/data/models.dart';
import 'package:accentrix_pms/data/store.dart';
import 'package:accentrix_pms/main.dart';
import 'package:accentrix_pms/ui/shell.dart';
import 'package:accentrix_pms/ui/projects.dart';
import 'package:accentrix_pms/ui/war_room.dart';
import 'package:accentrix_pms/ui/widgets.dart';
import 'package:accentrix_pms/ui/work.dart';
import 'package:accentrix_pms/ui/banner.dart';
import 'package:accentrix_pms/ui/create.dart';
import 'package:accentrix_pms/ui/home.dart';
import 'package:accentrix_pms/ui/issues.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'helpers.dart';

Future<PmsStore> start(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final store = sampleStore();
  await tester.pumpWidget(PmsApp(store: store));
  await tester.pumpAndSettle();
  return store;
}

/// Someone who is not an admin.
class MemberStore extends PmsStore {
  MemberStore(super.j) : super(clock: () => DateTime(2026, 1, 1, 10));

  @override
  bool get isAdmin => false;
}

/// Refuses every status change, like a server that has a newer version.
class RefusingStore extends PmsStore {
  RefusingStore(super.j) : super(clock: () => DateTime(2026, 1, 1, 10));

  @override
  Future<void> setStatus(Task t, TaskStatus s, {String? note}) async =>
      throw const ApiException('VERSION_CONFLICT', 'Someone changed this.');
}

/// A room with 60 messages that gets new ones, and closes when told to.
class RoomStore extends PmsStore {
  RoomStore(super.j) : super(clock: () => DateTime(2026, 1, 1, 10));
  int count = 60, seen = 0;
  bool closed = false;
  final sent = <(String, List<String>)>[];

  RoomMessage _message(int n) => RoomMessage.fromJson({
    'number': n,
    'author': {'id': 'theo', 'name': 'Theo Lindqvist'},
    'text': 'Message $n',
    'mentions': const [],
    'links': const [],
    'createdAt': '2026-01-01T09:00:00',
  });

  @override
  Future<Room> loadRoom(String id) async => Room.fromJson({
    'project': {'id': id, 'name': 'Booking Portal'},
    'can': closed ? const <String>[] : const ['post'],
    'unread': 0,
    'mentioned': false,
    'lastRead': seen,
    'lastMessage': null,
    'people': [
      {'id': 'theo', 'name': 'Theo Lindqvist'},
      {'id': 'priya', 'name': 'Priya Nair'},
    ],
  });

  @override
  Future<(List<RoomMessage>, bool)> roomMessages(
    String id, {
    int? before,
    int? after,
  }) async {
    if (after != null) {
      return ([for (var n = after + 1; n <= count; n++) _message(n)], false);
    }
    final end = (before ?? count + 1) - 1;
    final from = end > 25 ? end - 24 : 1;
    return ([for (var n = from; n <= end; n++) _message(n)], from > 1);
  }

  @override
  Future<void> sendToRoom(String id, String text, List<String> people) async {
    if (closed) throw const ApiException('RECORD_CLOSED', 'It is closed.');
    sent.add((text, people));
    count++;
  }

  @override
  Future<void> markRoomRead(String id, int number) async => seen = number;
}

/// Takes one password and needs no server.
class FakeSession extends Session {
  FakeSession()
    : super(ApiClient(Uri.parse('https://pms.example.test/api/v1'))) {
    me = Me.fromJson({
      'id': 'u1',
      'name': 'Maya Rao',
      'email': 'maya@example.test',
      'role': 'lead',
    });
  }
  bool deleted = false;

  @override
  Future<void> deleteAccount(String password) async {
    if (password != 'right') {
      throw const ApiException('INVALID_CREDENTIALS', 'Wrong password.');
    }
    deleted = true;
  }
}

/// Sample records that count their reloads, which can be held back.
class CountingStore extends PmsStore {
  CountingStore(super.j) : super(clock: () => DateTime(2026, 1, 1, 10));
  int reloads = 0;
  Completer<void>? hold;

  @override
  bool get live => true;
  @override
  Future<void> refreshTasks() => _reload();
  @override
  Future<void> refreshProjects() => _reload();
  @override
  Future<void> refreshTimeline() => _reload();
  @override
  Future<void> refreshRecord(RecordType type, String id) => _reload();

  Future<void> _reload() async {
    reloads++;
    await hold?.future;
  }
}

/// Opens "Delete my account" from the menu under the initials.
Future<void> openDeletePage(WidgetTester tester, Session session) async {
  await tester.pumpWidget(
    AppScope(
      store: sampleStore(),
      page: ValueNotifier(AppPage.home),
      session: session,
      child: const PmsMaterialApp(home: Shell()),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byTooltip('Signed in as Maya Rao'));
  await tester.pumpAndSettle();
  expect(find.text('Privacy policy'), findsOneWidget);
  await tester.tap(find.text('Delete my account'));
  await tester.pumpAndSettle();
}

Future<void> goToPage(WidgetTester tester, AppPage page) async {
  if (find.byTooltip('Open menu').evaluate().isNotEmpty) {
    await tester.tap(find.byTooltip('Open menu'));
    await tester.pumpAndSettle();
  }
  final item = find.descendant(
    of: find.byType(Sidebar),
    matching: find.text(page.label),
  );
  await tester.scrollUntilVisible(
    item,
    80,
    scrollable: find
        .descendant(of: find.byType(Sidebar), matching: find.byType(Scrollable))
        .first,
  );
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

Future<void> show(WidgetTester tester, Finder f) async {
  await tester.scrollUntilVisible(
    f,
    150,
    scrollable: find
        .byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        )
        .last,
  );
  // The middle is clear of the top bar and the button at the bottom.
  await Scrollable.ensureVisible(tester.element(f), alignment: 0.5);
  await tester.pumpAndSettle();
}

void main() {
  // Run again for N2N: flutter test --dart-define-from-file=brands/n2n.json
  testWidgets('the menu shows only its own brand', (tester) async {
    await start(tester);
    await tester.tap(find.byTooltip('Open menu'));
    await tester.pumpAndSettle();
    final logo = tester.widget<Image>(find.byType(Image));
    expect(logo.semanticLabel, isN2n ? 'N2N Solutions' : 'Accentrix');
    expect(
      (logo.image as AssetImage).assetName,
      isN2n ? 'assets/logo-n2n.png' : 'assets/logo.png',
    );
    expect(
      tester.widget<MaterialApp>(find.byType(MaterialApp)).title,
      isN2n ? 'N2N PMS' : 'Accentrix PMS',
    );
  });

  for (final (name, size, scale) in [
    ('phone', const Size(390, 844), 1.0),
    ('small phone with large text', const Size(320, 640), 2.0),
    ('closed narrow fold', const Size(344, 882), 1.0),
    ('closed wide fold', const Size(466, 678), 1.0),
    ('open fold', const Size(626, 890), 1.0),
    ('open fold on its side', const Size(890, 626), 1.0),
    ('open fold with large text', const Size(626, 890), 2.0),
    ('tablet', const Size(800, 1200), 1.0),
    ('wide tablet', const Size(1280, 800), 1.0),
  ]) {
    testWidgets('every page and tab fits on a $name', (tester) async {
      await start(tester, size: size, textScale: scale);
      for (final page in AppPage.values) {
        await goToPage(tester, page);
        expect(tester.takeException(), isNull, reason: page.label);
        if (page == AppPage.work) {
          await tester.tap(find.byTooltip('Show as board'));
          await tester.pumpAndSettle();
          expect(find.byType(TaskBoard), findsOneWidget);
          expect(tester.takeException(), isNull, reason: 'Board');
        }
        final list = find
            .byWidgetPredicate(
              (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
            )
            .last;
        await tester.drag(list, const Offset(0, -3000));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: '${page.label} end');
      }
    });
  }

  testWidgets('status can be changed from the list', (tester) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.work);
    await tester.tap(find.byTooltip('Change status, now In progress'));
    await tester.pumpAndSettle();
    expect(find.text('Cancelled'), findsNothing);
    await tester.tap(find.text('Done').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('closes the task for good'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.task('T-204').status, TaskStatus.inProgress);
    await tester.enterText(find.byType(TextField).last, 'Script approved');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(store.task('T-204').status, TaskStatus.done);
    expect(find.text('No open tasks here.'), findsOneWidget);
  });

  testWidgets('a status chip brings its column in', (tester) async {
    await start(tester);
    await goToPage(tester, AppPage.work);
    await tester.tap(find.byTooltip('Show as board'));
    await tester.pumpAndSettle();
    Finder column(String s) => find.descendant(
      of: find.byType(DragTarget<Task>),
      matching: find.text(s),
    );
    // Opens on the first column with a task.
    expect(
      tester.getTopLeft(column('In progress')).dx,
      inInclusiveRange(16, 60),
    );
    await tester.tap(find.bySemanticsLabel('Needs review, 0'));
    await tester.pumpAndSettle();
    expect(
      tester.getTopLeft(column('Needs review')).dx,
      inInclusiveRange(16, 60),
    );
    // The chips move along, so the last one is swiped into view.
    await tester.drag(
      find.bySemanticsLabel('Needs review, 0'),
      const Offset(-300, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.bySemanticsLabel('Done, 0'));
    await tester.pumpAndSettle();
    expect(tester.getCenter(column('Done')).dx, inInclusiveRange(0, 390));
    // A half swipe comes to rest on a column.
    await tester.drag(column('Done'), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(column('Blocked')).dx, inInclusiveRange(16, 60));
    await tester.tap(find.byTooltip('Show as list'));
    await tester.pumpAndSettle();
    expect(find.byType(TaskBoard), findsNothing);
  });

  for (final size in const [Size(390, 844), Size(1280, 900)]) {
    testWidgets('a card is dragged on the board (${size.width})', (
      tester,
    ) async {
      final store = await start(tester, size: size);
      await goToPage(tester, AppPage.work);
      await tester.tap(find.byTooltip('Show as board'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final board = find.byType(TaskBoard);
      final card = find.descendant(
        of: board,
        matching: find.text(store.task('T-204').title),
      );
      Offset column(String label) => tester.getCenter(
        find.ancestor(
          of: find.descendant(
            of: find.byType(DragTarget<Task>),
            matching: find.text(label),
          ),
          matching: find.byType(DragTarget<Task>),
        ),
      );

      Future<void> dragTo(String label) async {
        await Scrollable.ensureVisible(tester.element(card), alignment: .5);
        await tester.pumpAndSettle();
        final finger = await tester.startGesture(tester.getCenter(card));
        await tester.pump(const Duration(milliseconds: 600));
        final y = tester.getCenter(card.first).dy;
        // Held at the edge, the board scrolls until the column is there.
        for (var i = 0; i < 200 && column(label).dx > size.width - 80; i++) {
          await finger.moveTo(Offset(size.width - 20 - i % 2, y));
          await tester.pump(const Duration(milliseconds: 50));
        }
        // Columns take a card once the board stands still and the finger moves.
        for (var i = 0; i < 4; i++) {
          await finger.moveTo(Offset(column(label).dx + i, y));
          await tester.pump(const Duration(milliseconds: 50));
        }
        await finger.up();
        await tester.pumpAndSettle();
      }

      await dragTo('Needs review');
      expect(store.task('T-204').status, TaskStatus.needsReview);
      // Not an allowed step, so nothing happens.
      await dragTo('Blocked');
      expect(store.task('T-204').status, TaskStatus.needsReview);
      await dragTo('Done');
      expect(find.textContaining('closes the task for good'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Script approved');
      await tester.pump();
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(store.task('T-204').status, TaskStatus.done);
      expect(card, findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }

  final confetti = find.byWidgetPredicate(
    (w) => w is CustomPaint && w.painter is ConfettiPainter,
  );
  // With motion allowed the backdrop never stops, so nothing ever settles.
  Future<void> wait(WidgetTester tester) async {
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> move(WidgetTester tester, PmsStore store, TaskStatus to) async {
    unawaited(
      changeStatus(
        tester.element(find.byType(WorkPage)),
        store,
        store.task('T-204'),
        to,
      ),
    );
    await wait(tester);
    if (find.text('Save').evaluate().isEmpty) return;
    await tester.enterText(find.byType(TextField).last, 'Script approved');
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
  }

  void allowMotion(WidgetTester tester) =>
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();

  testWidgets('finishing a task is celebrated once', (tester) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.work);
    allowMotion(tester);
    await move(tester, store, TaskStatus.needsReview);
    expect(confetti, findsNothing);
    await wait(tester);
    await move(tester, store, TaskStatus.done);
    expect(store.task('T-204').status, TaskStatus.done);
    expect(confetti, findsOneWidget);
    // Touches reach the page below.
    await tester.tap(find.byTooltip('Show as board'));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byType(TaskBoard), findsOneWidget);
    expect(confetti, findsOneWidget);
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(confetti, findsNothing);
    await wait(tester);
    expect(tester.takeException(), isNull);
  });

  testWidgets('no confetti with reduced motion', (tester) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.work);
    await move(tester, store, TaskStatus.done);
    expect(store.task('T-204').status, TaskStatus.done);
    expect(confetti, findsNothing);
  });

  testWidgets('no confetti when the change is refused', (tester) async {
    await start(tester);
    await goToPage(tester, AppPage.work);
    allowMotion(tester);
    await move(
      tester,
      RefusingStore(jsonDecode(File('assets/sample.json').readAsStringSync())),
      TaskStatus.done,
    );
    expect(find.text('Someone changed this.'), findsOneWidget);
    expect(confetti, findsNothing);
    await wait(tester);
  });

  testWidgets('a finished task is closed but readable', (tester) async {
    final store = await start(tester);
    final t = store.task('T-204');
    store.attachments.add(
      Attachment(t.id, 'plan.pdf', null, store.now, size: 9, notScanned: true),
    );
    await store.setStatus(t, TaskStatus.done, note: 'Script approved');
    open(tester.element(find.byType(PageFrame).first), TaskPage(t.id));
    await tester.pumpAndSettle();
    expect(find.text('Move to'), findsNothing);
    await tester.scrollUntilVisible(
      find.textContaining('Not virus-scanned'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Add files'), findsNothing);
    expect(find.byTooltip('Remove plan.pdf'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('Comments'),
      200,
      scrollable: find.byType(Scrollable).last,
    );
    expect(find.text('Add comment'), findsNothing);
    expect(find.text('Log hours'), findsOneWidget);
    await tester.tap(find.text('Create follow-up task'));
    await tester.pumpAndSettle();
    expect(find.text('Follow-up to T-204: ${t.title}'), findsOneWidget);
  });

  testWidgets('end-of-day update is prefilled, checked and saved', (
    tester,
  ) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.work);
    await tester.tap(find.text('Write end-of-day update'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save update'));
    await tester.pumpAndSettle();
    expect(find.text('Add completed work or a blocker'), findsOneWidget);
    await tester.enterText(find.byType(TextFormField).first, 'Script is final');
    await tester.tap(find.text('Save update'));
    await tester.pumpAndSettle();
    expect(store.updates.first.completed, 'Script is final');
    expect(store.updates.first.taskId, 'T-204');
    expect(store.updates.first.nextAction, isNotEmpty);
  });

  testWidgets('a repeated issue must be reviewed before it is created', (
    tester,
  ) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.issues);
    await tester.tap(find.text('New issue'));
    await tester.pumpAndSettle();
    Future<void> pick(int index, String option) async {
      final box = find
          .byWidgetPredicate((w) => w is DropdownButtonFormField<String>)
          .at(index);
      await tester.ensureVisible(box);
      await tester.tap(box);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    await tester.enterText(find.byType(TextFormField).at(0), 'Export time off');
    await pick(0, 'Operations Reports');
    await tester.enterText(find.byType(TextFormField).at(2), 'Export');
    await tester.pumpAndSettle();
    await pick(1, 'Theo Lindqvist');
    final severity = find.byType(DropdownButtonFormField<Severity>);
    await tester.ensureVisible(severity);
    await tester.tap(severity);
    await tester.pumpAndSettle();
    await tester.tap(find.text('High').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).at(3), 'Two hours off');
    await tester.tap(find.text('Check for earlier issues'));
    await tester.pumpAndSettle();
    expect(find.text('Create issue'), findsNothing);
    await tester.tap(find.text('Review I-031 to continue'));
    await tester.pumpAndSettle();
    expect(find.text('Issue I-031'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Create issue'), findsNothing);
    await show(tester, find.text('Link as repeat'));
    await tester.tap(find.text('Link as repeat'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create issue'));
    await tester.pumpAndSettle();
    expect(find.text('Issue I-032'), findsOneWidget);
    expect(store.issue('I-032').relatedIssueIds, ['I-031']);

    await tester.tap(find.text('Resolve issue'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Reset the zone');
    await tester.pump();
    await tester.tap(find.text('Resolve'));
    await tester.pumpAndSettle();
    expect(store.issue('I-032').resolution, 'Reset the zone');
    expect(find.text('Resolve issue'), findsNothing);
    await tester.tap(find.text('Confirm the fix works'));
    await tester.pumpAndSettle();
    expect(store.issue('I-032').verifiedById, 'maya');
  });

  testWidgets('a demo can be completed with its follow-up', (tester) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.clients);
    await tester.tap(find.text('Booking flow walkthrough'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Record outcome'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'Approved');
    await tester.tap(find.text('Add decision'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Go live in January');
    await tester.pump();
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    Future<void> choose(Finder field, String option) async {
      await show(tester, field);
      await tester.tap(field);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    await show(tester, find.text('Follow-up task'));
    await tester.enterText(find.byType(TextFormField).last, 'Send the recap');
    await choose(find.byType(PersonPicker), 'Jonas Weber');
    await show(tester, find.byType(DayField));
    await tester.tap(find.byType(DayField));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await choose(find.byType(DropdownButtonFormField<int>), '2 days');
    await tester.tap(find.text('Complete demo'));
    await tester.pumpAndSettle();
    expect(store.demos.first.status, DemoStatus.completed);
    expect(store.demos.first.decisions.single.text, 'Go live in January');
    final next = store.task(store.demos.first.followUpTaskId!);
    expect((next.title, next.ownerIds.single), ('Send the recap', 'jonas'));
  });

  testWidgets('tasks, projects and demos can be created', (tester) async {
    final store = await start(tester);
    Future<void> type(String label, String text) async {
      final box = find.descendant(
        of: find.byWidgetPredicate((w) => w is Field && w.label == label),
        matching: find.byType(TextFormField),
      );
      await show(tester, box);
      await tester.enterText(box, text);
    }

    Future<void> pick(String label, String option) async {
      final box = find.byWidgetPredicate((w) => w is Field && w.label == label);
      await show(tester, box);
      await tester.tap(
        find.descendant(
          of: box,
          matching: find.byWidgetPredicate((w) => w is DropdownButtonFormField),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    await goToPage(tester, AppPage.projects);
    await tester.tap(find.text('New project'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Create project'));
    await tester.pumpAndSettle();
    expect(find.text('Please fill this in'), findsWidgets);
    await type('Name', 'Loyalty App');
    await type('Outcome', 'Guests collect points');
    await pick('Client', 'Fable Harbor');
    await pick('Lead', 'Maya Rao');
    await tester.tap(find.text('Create project'));
    await tester.pumpAndSettle();
    final project = store.projects.last;
    expect((project.name, project.ownerId), ('Loyalty App', 'maya'));

    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New task'));
    await tester.pumpAndSettle();
    await type('Title', 'Draw the points screen');
    for (final name in ['Priya Nair', 'Jonas Weber']) {
      final chip = find.widgetWithText(FilterChip, name);
      await show(tester, chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text('Create task'));
    await tester.pumpAndSettle();
    final task = store.tasks.last;
    expect(task.projectId, project.id);
    expect(task.ownerIds, ['priya', 'jonas']);
    expect(task.status, TaskStatus.draft);
    expect(find.text('Task ${task.code}'), findsOneWidget);

    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Demos'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('New demo'));
    await tester.pumpAndSettle();
    await type('Title', 'First look');
    await pick('Owner', 'Maya Rao');
    final starts = find.byType(DayField);
    await Scrollable.ensureVisible(tester.element(starts), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(starts);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Next month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await type('Agenda', 'Points screen\n\nQuestions');
    await type('Client attendees', 'Rosa');
    await tester.tap(find.text('Create demo'));
    await tester.pumpAndSettle();
    final demo = store.demos.last;
    expect(demo.agenda, ['Points screen', 'Questions']);
    expect((demo.projectId, demo.attendees.single.name), (project.id, 'Rosa'));
    expect(demo.startsAt.hour, 9);
  });

  testWidgets('an admin edits a client\'s contact', (tester) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.clients);
    await tester.tap(find.text('Clients'));
    await tester.pumpAndSettle();
    expect(find.text('+1 202 555 0143'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Call'), findsOneWidget);
    await tester.tap(find.byTooltip('Edit Juniper Lane'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(1), 'Dana');
    await tester.enterText(fields.at(2), 'call me');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Use a phone number'), findsOneWidget);
    await tester.enterText(fields.at(2), '+91 98765 43210');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final saved = store.clients[1];
    expect(
      (saved.contactName, saved.contactPhone),
      ('Dana', '+91 98765 43210'),
    );
    expect(find.text('+91 98765 43210'), findsOneWidget);
  });

  testWidgets('only an admin can add a demo from the past', (tester) async {
    await start(tester);
    final context = tester.element(find.byType(Shell));
    open(context, const NewDemoPage()).ignore();
    await tester.pumpAndSettle();
    expect(find.text('Starts (Asia/Kolkata)'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(find.text('Started (Asia/Kolkata)'), findsOneWidget);
    await show(tester, find.byType(DayField));
    await tester.tap(find.byType(DayField));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Previous month'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('15'));
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(find.textContaining('15 Nov'), findsOneWidget);

    await tester.pumpWidget(
      PmsApp(
        key: UniqueKey(),
        store: MemberStore(
          jsonDecode(File('assets/sample.json').readAsStringSync()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    open(tester.element(find.byType(Shell)), const NewDemoPage()).ignore();
    await tester.pumpAndSettle();
    expect(find.text('Starts (Asia/Kolkata)'), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
  });

  testWidgets('an admin manages categories and a project\'s client', (
    tester,
  ) async {
    final store = await start(tester);
    Project portal() => store.project('P-11');
    Future<void> tap(Finder f) async {
      await show(tester, f);
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> answer(String text, String action) async {
      await tester.enterText(find.byType(TextField), text);
      await tester.pump();
      await tap(find.text(action));
    }

    await goToPage(tester, AppPage.projects);
    await tap(find.text('Project categories'));
    await tap(find.text('New category'));
    await answer('Mobile apps', 'Save');
    await tap(find.byTooltip('Rename Mobile apps'));
    await answer('Phone apps', 'Save');
    expect(store.categories.last.name, 'Phone apps');

    // Removing one asks first, and its projects stay.
    await tap(find.byTooltip('Remove Web apps'));
    expect(find.textContaining('2 projects use it'), findsOneWidget);
    await tap(find.text('Keep'));
    expect(portal().categoryId, 'K-02');
    await tap(find.byTooltip('Remove Web apps'));
    await tap(find.text('Remove'));
    expect(portal().categoryId, isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tap(find.text('Booking Portal'));
    await tap(find.text('Change client or category'));
    await tap(find.text('Fable Harbor').last);
    await tap(find.text('Juniper Lane').last);
    expect(find.textContaining('keep their client'), findsOneWidget);
    await tap(find.text('No category').last);
    await tap(find.text('Phone apps').last);
    await tap(find.text('Save project'));
    expect(portal().clientId, 'C-02');
    expect(portal().categoryId, store.categories.last.id);
    expect(store.demos.first.clientId, 'C-01');
    expect(find.text('Phone apps'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await goToPage(tester, AppPage.clients);
    await tap(find.text('Clients').last);
    await tap(find.byTooltip('Edit Juniper Lane'));
    await tester.enterText(
      find.byType(TextFormField).first,
      'Juniper Lane Ltd',
    );
    await tap(find.text('Save changes'));
    expect(store.clientName('C-02'), 'Juniper Lane Ltd');
  });

  testWidgets('an admin decides on a task request', (tester) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.clients);
    await tester.tap(find.text('Task requests'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    final save = find.text('Approve and create task');
    await tester.tap(save);
    await tester.pumpAndSettle();
    // Nothing happens until someone is chosen.
    expect(store.waitingRequests, hasLength(1));
    await tester.tap(find.widgetWithText(FilterChip, 'Priya Nair'));
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(store.waitingRequests, isEmpty);
    expect(store.tasks.last.title, 'Add a gift card field');
    expect(store.tasks.last.ownerIds, ['priya']);
    expect(find.text('Approved'), findsOneWidget);
  });

  testWidgets('a mention is read in its room and its task opens', (
    tester,
  ) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.rooms);
    expect(find.text('1 new · @you'), findsOneWidget);
    await tester.tap(find.text('Booking Portal'));
    await tester.pumpAndSettle();
    expect(store.rooms.first.unread, 0);
    await tester.tapOnText(find.textRange.ofSubstring('T-204'));
    await tester.pumpAndSettle();
    expect(find.byType(TaskPage), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(RoomView), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('1 new · @you'), findsNothing);
  });

  testWidgets('the chat bubble opens the rooms over any page', (tester) async {
    final store = await start(tester);
    final bubble = find.byType(FloatingActionButton);
    expect(find.byTooltip('Chat, 1 unread'), findsOneWidget);
    // It stays above the button at the bottom of a page.
    await goToPage(tester, AppPage.projects);
    await tester.tap(find.text('Booking Portal'));
    await tester.pumpAndSettle();
    expect(bubble, findsOneWidget);
    await tester.tap(bubble);
    await tester.pumpAndSettle();
    expect(find.byType(WarRoomsPage), findsOneWidget);
    expect(bubble, findsNothing);
    await tester.tap(find.text('Booking Portal'));
    await tester.pumpAndSettle();
    expect(find.byType(RoomView), findsOneWidget);
    expect(bubble, findsNothing);
    expect(store.rooms.first.unread, 0);
    // Back to the page it was opened from.
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.byType(ProjectPage), findsOneWidget);
    expect(find.byTooltip('Chat, 0 unread'), findsOneWidget);
  });

  testWidgets('a room is written in, read back and closed', (tester) async {
    await start(tester);
    final store = RoomStore(
      jsonDecode(File('assets/sample.json').readAsStringSync()),
    );
    await tester.pumpWidget(PmsApp(key: UniqueKey(), store: store));
    await tester.pumpAndSettle();
    await goToPage(tester, AppPage.projects);
    await tester.tap(find.text('Booking Portal'));
    await tester.pumpAndSettle();
    await show(tester, find.text('War Room (1)'));
    await tester.tap(find.text('War Room (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Message 60'), findsOneWidget);
    expect(store.seen, 60);

    // A mention is picked from the list.
    final box = find.byType(TextField);
    await tester.enterText(box, 'Look at this @pri');
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ActionChip, 'Theo Lindqvist'), findsNothing);
    await tester.tap(find.widgetWithText(ActionChip, 'Priya Nair'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(store.sent.single.$1, 'Look at this @Priya Nair');
    expect(store.sent.single.$2, ['priya']);
    expect(find.text('Message 61'), findsOneWidget);

    // Older messages load on the way up, down to the first.
    final list = find.byType(ListView);
    for (var i = 0; i < 12; i++) {
      await tester.drag(list, const Offset(0, 600));
      await tester.pumpAndSettle();
    }
    expect(find.text('Message 1'), findsOneWidget);

    // A new message waits while someone reads further up.
    store.count++;
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    expect(find.text('Message 1'), findsOneWidget);
    expect(store.seen, 61);
    await tester.tap(find.text('1 new'));
    await tester.pumpAndSettle();
    expect(find.text('Message 62'), findsOneWidget);
    expect(store.seen, 62);

    // Closing keeps what was typed, and leaving does too.
    await tester.enterText(box, 'One more thing');
    await tester.pumpAndSettle();
    // The selected tab is still in view.
    expect(tester.getRect(find.text('War Room (1)')).right, lessThan(390));
    await show(tester, find.text('Tasks'));
    await tester.tap(find.text('Tasks'));
    await tester.pumpAndSettle();
    await show(tester, find.text('War Room (1)'));
    await tester.tap(find.text('War Room (1)'));
    await tester.pumpAndSettle();
    expect(find.text('One more thing'), findsOneWidget);
    store.closed = true;
    await tester.tap(find.byTooltip('Send'));
    await tester.pumpAndSettle();
    expect(find.textContaining('This room is closed'), findsOneWidget);
    expect(find.text('One more thing'), findsOneWidget);
    expect(find.byTooltip('Send'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opening the phone keeps the form and lays cards side by side', (
    tester,
  ) async {
    await start(tester, size: const Size(466, 678));
    await goToPage(tester, AppPage.projects);
    final cards = find.byType(AppCard);
    expect(
      tester.getTopLeft(cards.at(0)).dx,
      tester.getTopLeft(cards.at(1)).dx,
    );
    tester.view.physicalSize = const Size(626, 890);
    await tester.pumpAndSettle();
    // Both cards get the same width, and nothing fades out on the way.
    expect(
      tester.getTopRight(cards.at(0)).dx + tester.getTopLeft(cards.at(1)).dx,
      626,
    );

    tester.view.physicalSize = const Size(466, 678);
    await tester.pumpAndSettle();
    open(tester.element(cards.first), const NewDemoPage()).ignore();
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextFormField).first, 'First look');
    await tester.tap(
      find.byWidgetPredicate((w) => w is DropdownButtonFormField<String>).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Booking Portal').last);
    await tester.pumpAndSettle();
    await tester.drag(
      find.byType(SingleChildScrollView).last,
      const Offset(0, -2000),
    );
    await tester.pumpAndSettle();
    for (final size in const [
      Size(626, 890),
      Size(1280, 800),
      Size(466, 678),
    ]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      expect(find.text('First look'), findsOneWidget);
      expect(find.text('Booking Portal'), findsOneWidget);
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('a task can change owner and take a comment', (tester) async {
    final store = await start(tester);
    open(
      tester.element(find.byType(HomePage)),
      const TaskPage('T-204'),
    ).ignore();
    await tester.pumpAndSettle();
    await show(tester, find.text('Change'));
    await tester.tap(find.text('Change'));
    await tester.pumpAndSettle();
    Future<void> tap(Finder what) async {
      await tester.tap(what);
      await tester.pumpAndSettle();
    }

    final theo = find.widgetWithText(FilterChip, 'Theo Lindqvist');
    final maya = find.widgetWithText(FilterChip, 'Maya Rao');
    // Nothing to save yet.
    await tap(find.text('Save owners'));
    expect(find.text('Please fill this in'), findsNothing);
    await tap(maya);
    await tap(find.text('Save owners'));
    expect(find.text('Choose at least one'), findsOneWidget);
    expect(find.text('Please fill this in'), findsOneWidget);
    await tap(maya);
    await tap(theo);
    await tester.enterText(find.byType(TextFormField), 'Theo joins');
    await tap(find.text('Save owners'));
    expect(store.task('T-204').ownerIds, ['maya', 'theo']);
    expect(store.activity.first.text, contains('Theo joins'));
    expect(find.text('Maya Rao, Theo Lindqvist'), findsOneWidget);

    // Still Maya's own task when someone else is the first owner.
    store.task('T-204').ownerIds = ['theo', 'maya'];
    expect(store.nextMove?.id, 'T-204');
    await show(tester, find.text('Change'));
    await tap(find.text('Change'));
    await tap(maya);
    await tester.enterText(find.byType(TextFormField), 'Maya is on leave');
    await tap(find.text('Save owners'));
    expect(store.task('T-204').ownerIds, ['theo']);

    await show(tester, find.byType(TextField));
    await tester.enterText(find.byType(TextField), 'Looks good');
    await tester.pumpAndSettle();
    await show(tester, find.text('Add comment'));
    await tester.tap(find.text('Add comment'));
    await tester.pumpAndSettle();
    expect(store.commentsOn('T-204').single.internal, isTrue);
    expect(find.text('Looks good'), findsOneWidget);
  });

  testWidgets('new dates show what moves before they are approved', (
    tester,
  ) async {
    final store = await start(tester);
    final task = store.task('T-204');
    final due = store.dueOf(task)!;
    open(
      tester.element(find.byType(HomePage)),
      const TaskPage('T-204'),
    ).ignore();
    await tester.pumpAndSettle();
    await show(tester, find.text('Change dates'));
    await tester.tap(find.text('Change dates'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DaysPicker));
    await tester.pumpAndSettle();
    await tester.tap(find.text('10 days').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('See what moves'));
    await tester.pumpAndSettle();
    expect(find.textContaining('T-204 · due'), findsOneWidget);
    expect(store.dueOf(task), due);
    await tester.tap(find.text('Approve new dates'));
    await tester.pumpAndSettle();
    expect(store.dueOf(task)!.isAfter(due), isTrue);
    expect(find.byType(TaskPage), findsOneWidget);
  });

  testWidgets('hours can be logged once an issue is resolved', (tester) async {
    final store = await start(tester);
    final issue = store.issues.firstWhere((i) => i.resolved);
    open(tester.element(find.byType(HomePage)), IssuePage(issue.id)).ignore();
    await tester.pumpAndSettle();
    await show(tester, find.text('Log hours'));
    await tester.tap(find.text('Log hours'));
    await tester.pumpAndSettle();
    final fields = find.byType(TextFormField);
    await tester.enterText(fields.at(0), '0');
    await tester.tap(find.text('Send for review'));
    await tester.pumpAndSettle();
    expect(find.text('Enter 0.25 to 500 hours'), findsOneWidget);
    await tester.enterText(fields.at(0), '1,5');
    await tester.enterText(fields.at(1), 'Found the cause');
    await tester.enterText(fields.at(2), 'Bug fix');
    await tester.enterText(fields.at(3), 'Export');
    final size = find.byWidgetPredicate(
      (w) => w is DropdownButtonFormField<WorkSize>,
    );
    await show(tester, size);
    await tester.tap(size);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Small').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Send for review'));
    await tester.pumpAndSettle();
    expect(store.effortOn(issue.id).single.hours, 1.5);
    await show(tester, find.text('Waiting for review'));
    expect(find.textContaining('1.5 hours'), findsOneWidget);
  });

  testWidgets('a notification card opens its record, or goes away', (
    tester,
  ) async {
    final store = await start(tester, size: const Size(320, 640), textScale: 2);
    final opened = <(RecordType, String)>[];
    final sounds = <String>[];
    const alert = MethodChannel('pms/alert');
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      alert,
      (c) async => sounds.add(c.method),
    );
    addTearDown(() => messenger.setMockMethodCallHandler(alert, null));
    Future<void> arrive(String type, (RecordType, String)? record) async {
      showBanner(
        tester.state<NavigatorState>(find.byType(Navigator).first).overlay!,
        store,
        (text: 'Task T-204 was assigned to you', type: type, record: record),
        onOpen: opened.add,
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
      expect(tester.takeException(), isNull);
      expect(tester.getSize(find.byType(Dismissible)).height, lessThan(320));
    }

    final close = find.byTooltip('Dismiss');
    await arrive('task_assigned', (RecordType.task, 'T-204'));
    expect(find.text('NEW TASK FOR YOU · T-204'), findsOneWidget);
    expect(sounds, ['play']);
    await tester.tap(find.text('NEW TASK FOR YOU · T-204'));
    await tester.pumpAndSettle();
    expect(opened, [(RecordType.task, 'T-204')]);
    expect(close, findsNothing);

    await arrive('comment_added', (RecordType.task, 'T-204'));
    expect(find.text('NEW COMMENT · T-204'), findsOneWidget);

    // A record this person hasn't loaded, then a newer one in its place.
    await arrive('task_assigned', (RecordType.task, 'gone'));
    expect(find.text('Task T-204 was assigned to you'), findsOneWidget);
    await arrive('something_new', null);
    expect(close, findsOneWidget);
    await tester.drag(close, const Offset(0, -300));
    await tester.pumpAndSettle();
    expect(close, findsNothing);

    await arrive('reminder_due', null);
    await tester.pump(const Duration(seconds: 7));
    await tester.pumpAndSettle();
    expect(close, findsNothing);
  });

  testWidgets('deleting the account asks for the password', (tester) async {
    await start(tester, size: const Size(320, 640), textScale: 2);
    final session = FakeSession();
    await openDeletePage(tester, session);
    final button = find.widgetWithText(GlassButton, 'Delete my account');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(session.deleted, isFalse);
    final field = find.byType(TextFormField);
    await tester.ensureVisible(field);
    await tester.enterText(field, 'wrong');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('Wrong password.'), findsOneWidget);
    await tester.enterText(field, 'right');
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(session.deleted, isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a demo shows its comments and takes new ones', (tester) async {
    final store = await start(tester);
    final demo = store.demos.firstWhere((d) => d.allows('edit'));
    open(tester.element(find.byType(Shell)), DemoPage(demo.id));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(CommentsCard),
      matching: find.byType(TextField),
    );
    await show(tester, field);
    await tester.enterText(field, 'Client asked for the price list');
    await tester.pumpAndSettle();
    final add = find.widgetWithText(GlassButton, 'Add comment');
    await show(tester, add);
    await tester.tap(add);
    await tester.pumpAndSettle();
    expect(store.commentsOn(demo.id), hasLength(1));
    expect(find.text('Client asked for the price list'), findsOneWidget);
  });

  testWidgets('task and project pages refresh every five seconds', (
    tester,
  ) async {
    await start(tester);
    final store = CountingStore(
      jsonDecode(File('assets/sample.json').readAsStringSync()),
    );
    final page = ValueNotifier(AppPage.home);
    await tester.pumpWidget(
      AppScope(
        store: store,
        page: page,
        child: const PmsMaterialApp(home: Shell()),
      ),
    );
    Future<int> reloadsIn(int seconds) async {
      final before = store.reloads;
      for (var i = 0; i < seconds; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      return store.reloads - before;
    }

    expect(await reloadsIn(11), 0, reason: 'Home');
    for (final p in [AppPage.work, AppPage.projects, AppPage.timeline]) {
      page.value = p;
      await tester.pumpAndSettle();
      expect(await reloadsIn(10), 2, reason: p.label);
    }

    final shell = tester.element(find.byType(Shell));
    for (final record in [
      IssuePage(store.issues.first.id),
      DemoPage(store.demos.first.id),
    ]) {
      open(shell, record);
      await tester.pumpAndSettle();
      expect(await reloadsIn(10), 2, reason: '$record');
      Navigator.of(tester.element(find.byWidget(record))).pop();
      await tester.pumpAndSettle();
    }
    open(shell, const TaskPage('T-204'));
    await tester.pumpAndSettle();
    final field = find.descendant(
      of: find.byType(CommentsCard),
      matching: find.byType(TextField),
    );
    await show(tester, field);
    await tester.enterText(field, 'Half a sentence');
    // Only the page on top refreshes, and typed text stays.
    expect(await reloadsIn(10), 2, reason: 'Task');
    expect(find.text('Half a sentence'), findsOneWidget);

    store.hold = Completer();
    expect(await reloadsIn(20), 1, reason: 'slow connection');
    store.hold!.complete();
    store.hold = null;
    await tester.pump();

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    expect(await reloadsIn(10), 0, reason: 'app hidden');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    expect(await reloadsIn(10), 2, reason: 'app back');

    open(tester.element(find.byType(TaskPage)), const NewProjectPage());
    await tester.pumpAndSettle();
    expect(await reloadsIn(10), 0, reason: 'form open');
  });

  testWidgets('a demo is edited, and only its notes once it is over', (
    tester,
  ) async {
    final store = await start(tester);
    final field = find.byType(TextFormField);
    Future<void> edit(Demo demo, String button) async {
      open(tester.element(find.byType(HomePage)), DemoPage(demo.id)).ignore();
      await tester.pumpAndSettle();
      await show(tester, find.text(button));
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }

    await edit(store.demos.first, 'Edit demo');
    expect(field, findsNWidgets(5));
    await tester.enterText(field.at(0), 'Create a booking\n\nPrices');
    await tester.enterText(field.at(1), 'Rosa');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    final demo = store.demos.first;
    expect(demo.agenda, ['Create a booking', 'Prices']);
    expect(demo.attendees.map((a) => (a.name, a.client)), [
      ('Rosa', true),
      ('Maya Rao', false),
      ('Theo Lindqvist', false),
    ]);
    expect(demo.internalNotes, startsWith('Keep the reporting'));
    expect(find.byType(DemoPage), findsOneWidget);
    await show(tester, find.byType(AttachmentsCard));
    await tester.pageBack();
    await tester.pumpAndSettle();

    await edit(store.demos.last, 'Edit notes');
    expect(field, findsNWidgets(2));
    await tester.enterText(field.at(0), '');
    await tester.tap(find.text('Save changes'));
    await tester.pumpAndSettle();
    expect(store.demos.last.clientNotes, isNull);
    expect(store.demos.last.agenda, hasLength(2));
  });

  testWidgets('a task shows its estimate', (tester) async {
    final store = await start(tester);
    open(
      tester.element(find.byType(HomePage)),
      const TaskPage('T-204'),
    ).ignore();
    await tester.pumpAndSettle();
    expect(
      find.text('2 to 3.5 hours · The last two demo scripts'),
      findsOneWidget,
    );
    expect(store.tasks.last.estimate, isNull);
  });

  testWidgets('a demo can be canceled with a reason', (tester) async {
    final store = await start(tester);
    await goToPage(tester, AppPage.clients);
    await tester.tap(find.text('Booking flow walkthrough'));
    await tester.pumpAndSettle();
    await show(tester, find.text('Cancel demo'));
    await tester.tap(find.text('Cancel demo'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Client asked');
    await tester.pump();
    await tester.tap(find.text('Cancel demo').last);
    await tester.pumpAndSettle();
    expect(store.demos.first.status, DemoStatus.canceled);
    expect(find.text('Record outcome'), findsNothing);
  });

  testWidgets('reminders can be snoozed and dismissed', (tester) async {
    final store = await start(tester);
    await tester.tap(find.byTooltip('Reminders, 2 due'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Snooze').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tomorrow at 9:00 AM'));
    await tester.pumpAndSettle();
    expect(store.dueReminderCount, 1);
    await tester.tap(find.text('Dismiss').first);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Already done');
    await tester.pump();
    await tester.tap(find.text('Dismiss').last);
    await tester.pumpAndSettle();
    expect(store.dueReminderCount, 0);
  });

  testWidgets('search opens the first match', (tester) async {
    await start(tester);
    await tester.tap(find.byTooltip('Search pages and actions'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'timel');
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.go);
    await tester.pumpAndSettle();
    expect(find.text('This week'), findsOneWidget);
  });

  testWidgets('a report figure opens the records behind it', (tester) async {
    await start(tester);
    await goToPage(tester, AppPage.reports);
    await tester.tap(find.text('Blocked'));
    await tester.pumpAndSettle();
    expect(find.byType(TaskCard), findsOneWidget);
    expect(find.textContaining('T-211'), findsOneWidget);
  });

  testWidgets('back from a main page returns to Home', (tester) async {
    await start(tester);
    await goToPage(tester, AppPage.reports);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Good morning, Maya.'), findsOneWidget);
  });

  group('motion', () {
    double opacityOf(WidgetTester tester, Finder f) => tester
        .widget<Opacity>(
          find.ancestor(of: f, matching: find.byType(Opacity)).first,
        )
        .opacity;

    Future<void> openIssues(WidgetTester tester, {required bool still}) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: still);
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(PmsApp(store: sampleStore()));
      goTo(tester.element(find.byType(HomePage)), AppPage.issues);
      await tester.pump();
    }

    testWidgets(
      'cards ease in, again on a new tab, and the search text stays',
      (tester) async {
        await openIssues(tester, still: false);
        final card = find.byType(IssueCard);
        expect(opacityOf(tester, card), 0);
        await tester.pumpAndSettle();
        expect(opacityOf(tester, card), 1);

        await tester.enterText(find.byType(TextField), 'export');
        await tester.tap(find.text('Resolved').first);
        await tester.pump();
        expect(opacityOf(tester, card), 0);
        expect(find.text('export'), findsOneWidget);
        await tester.pumpAndSettle();
        expect(opacityOf(tester, card), 1);
      },
    );

    testWidgets('reduced motion shows everything at once', (tester) async {
      await openIssues(tester, still: true);
      await tester.pump();
      expect(opacityOf(tester, find.byType(IssueCard)), 1);
    });
  });
}
