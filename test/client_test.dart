import 'package:accentrix_pms/api/client.dart';
import 'package:accentrix_pms/data/session.dart';
import 'package:accentrix_pms/ui/client_app.dart';
import 'package:accentrix_pms/ui/widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Answers like the server does for a client login, and refuses every address
/// that a client may not use.
class ClientApi extends ApiClient {
  ClientApi() : super(Uri.parse('https://pms.example.test/api/v1'));
  final asked = <Object?>[];
  final paths = <String>{};

  static const project = {
    'id': 'p1',
    'code': 'P-012',
    'name': 'Operations Reports',
    'status': 'active',
    'startDate': '2026-12-01',
    'targetDate': '2027-01-29',
    'progress': {'done': 1, 'total': 2},
    'milestones': [
      {
        'id': 'm1',
        'title': 'First version',
        'currentDate': '2027-01-08',
        'done': false,
      },
    ],
  };
  static const request1 = {
    'id': 'r1',
    'code': 'R-001',
    'version': 1,
    'project': {'id': 'p1', 'code': 'P-012', 'name': 'Operations Reports'},
    'client': {'id': 'c1', 'name': 'Juniper Lane'},
    'title': 'Export as PDF',
    'details': null,
    'status': 'declined',
    'requestedBy': {'id': 'dana', 'name': 'Dana Cole'},
    'createdAt': '2026-12-24T05:00:00.000Z',
    'decidedAt': '2026-12-24T06:00:00.000Z',
    'reason': 'Already planned for January',
  };

  @override
  Future<dynamic> request(
    String method,
    String path, [
    Object? body,
    bool raw = false,
  ]) async {
    paths.add(path);
    if (method == 'POST' && path == '/client/requests') {
      asked.add(body);
      return {
        ...request1,
        'id': 'r2',
        'code': 'R-002',
        'title': (body! as Map)['title'],
        'status': 'pending',
        'reason': null,
      };
    }
    return switch (path) {
      '/me' => {
        'id': 'dana',
        'role': 'client',
        'client': {'id': 'c1', 'name': 'Juniper Lane'},
        'workspace': {'name': 'Accentrix', 'timeZone': 'Asia/Kolkata'},
      },
      '/client/projects' => {
        'items': [project],
      },
      '/client/requests' => {
        'items': [request1],
      },
      '/client/projects/p1' => {
        ...project,
        'tasks': [
          {
            'id': 't1',
            'code': 'T-210',
            'title': 'Draw the monthly report',
            'status': 'in_progress',
            'dueDate': '2026-12-30',
          },
        ],
        'demos': [
          {
            'id': 'd1',
            'code': 'D-040',
            'title': 'Report walkthrough',
            'status': 'scheduled',
            'startsAt': '2026-12-30T05:00:00.000Z',
            'timeZone': 'Asia/Kolkata',
            'durationMinutes': 30,
            'agenda': ['Filters'],
            'clientNotes': 'Bring last month\'s numbers',
          },
        ],
      },
      _ when path.startsWith('/client/comments?targetType=task') => {
        'items': [
          {
            'id': 'c1',
            'author': {'id': 'theo', 'name': 'Theo Lindqvist'},
            'text': 'The first draft is ready',
            'createdAt': '2026-12-24T05:00:00.000Z',
          },
        ],
        'nextCursor': null,
      },
      _ when path.startsWith('/client/comments?') => {
        'items': const [],
        'nextCursor': null,
      },
      _ => throw const ApiException('FORBIDDEN', 'Not for clients.'),
    };
  }
}

Future<ClientApi> startClient(WidgetTester tester, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  final api = ClientApi();
  final session = Session(api)
    ..me = Me.fromJson({
      'id': 'dana',
      'name': 'Dana Cole',
      'email': 'dana@example.test',
      'role': 'client',
    });
  await tester.pumpWidget(ClientApp(session));
  await tester.pumpAndSettle();
  return api;
}

void main() {
  for (final size in const [Size(390, 844), Size(1280, 800)]) {
    testWidgets('a client sees only their own pages (${size.width})', (
      tester,
    ) async {
      final api = await startClient(tester, size);
      Future<void> tap(Finder f) async {
        await tester.ensureVisible(f);
        await tester.tap(f);
        await tester.pumpAndSettle();
      }

      expect(find.text('Juniper Lane'), findsOneWidget);
      expect(find.byTooltip('Open menu'), findsNothing);
      expect(find.byTooltip('Search pages and actions'), findsNothing);
      expect(find.text('Timeline'), findsNothing);

      await tap(find.text('Operations Reports'));
      expect(find.text('1 of 2 tasks done'), findsOneWidget);
      expect(find.text('First version'), findsOneWidget);
      await tap(find.text('Draw the monthly report'));
      expect(find.text('The first draft is ready'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(find.text('Report walkthrough'));
      expect(find.text('Filters'), findsOneWidget);
      // 05:00 UTC is 10:30 in India.
      expect(find.textContaining('10:30 AM'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tap(find.widgetWithText(GlassButton, 'Request a task'));
      await tap(find.text('Send request'));
      expect(api.asked, isEmpty);
      await tester.enterText(find.byType(TextFormField).first, 'Add a logo');
      await tap(find.text('Send request'));
      expect(api.asked, [
        {'projectId': 'p1', 'title': 'Add a logo', 'details': null},
      ]);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tap(find.text('Requests'));
      expect(find.text('Reason: Already planned for January'), findsOneWidget);
      expect(tester.takeException(), isNull);

      expect(
        api.paths.where((p) => p != '/me' && !p.startsWith('/client/')),
        isEmpty,
      );
    });
  }
}
