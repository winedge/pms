import 'package:accentrix_pms/api/client.dart';
import 'package:accentrix_pms/data/live_store.dart';
import 'package:accentrix_pms/data/models.dart';
import 'package:accentrix_pms/data/session.dart';
import 'package:flutter_test/flutter_test.dart';

class DemoApi extends ApiClient {
  DemoApi() : super(Uri.parse('https://pms.example.test/api/v1'));
  final sent = <Object?>[];
  static const demo = {
    'id': 'd1',
    'code': 'D-040',
    'version': 7,
    'title': 'Report walkthrough',
    'projectId': 'p1',
    'clientId': 'c1',
    'ownerId': 'maya',
    'owner': {'id': 'maya', 'name': 'Maya Rao'},
    'status': 'scheduled',
    'startsAt': '2026-12-30T05:00:00.000Z',
    'agenda': ['Filters'],
    'attendees': [
      {
        'name': 'Maya Rao',
        'role': 'Lead',
        'side': 'internal',
        'invited': true,
        'attended': null,
      },
      {
        'name': 'Rosa',
        'role': 'Buyer',
        'side': 'client',
        'invited': false,
        'attended': null,
      },
    ],
    'checklist': [],
    'decisions': [],
    'clientNotes': 'Bring numbers',
    'internalNotes': null,
    'can': ['edit'],
  };

  static const client = {
    'id': 'c1',
    'version': 3,
    'name': 'Juniper Lane',
    'contactName': 'Rosa',
    'contactPhone': '+1 202 555 0143',
  };

  @override
  Future<dynamic> request(
    String method,
    String path, [
    Object? body,
    bool raw = false,
  ]) async {
    if (method == 'PATCH' || method == 'POST') {
      sent.add(body);
      return path.startsWith('/clients') ? client : demo;
    }
    if (path == '/me') {
      return {
        'id': 'maya',
        'name': 'Maya Rao',
        'workspace': {
          'name': 'Accentrix',
          'timeZone': 'Asia/Kolkata',
          'today': '2026-12-28',
        },
      };
    }
    return {
      'items': [
        if (path.startsWith('/demos')) demo,
        if (path.startsWith('/clients')) client,
      ],
      'nextCursor': null,
    };
  }
}

void main() {
  test('editing a demo sends only what changed, with whole people', () async {
    final api = DemoApi();
    final store = LiveStore(Session(api));
    await store.refresh();
    expect(store.problem, isNull);
    final d = store.demos.single;
    expect(d.attendees.last.label, 'Rosa (Buyer)');
    Future<void> edit({List<Attendee>? attendees, String? notes}) =>
        store.editDemo(
          d,
          agenda: [...d.agenda],
          attendees: attendees ?? d.attendees.reversed.toList(),
          clientNotes: notes,
          internalNotes: d.internalNotes,
        );

    await edit(notes: d.clientNotes);
    expect(api.sent, isEmpty);
    await edit();
    expect(api.sent.single, {'version': 7, 'clientNotes': null});
    await edit(
      attendees: [d.attendees.last, const Attendee('Theo', client: false)],
      notes: d.clientNotes,
    );
    expect(api.sent.last, {
      'version': 7,
      'attendees': [
        {
          'name': 'Rosa',
          'role': 'Buyer',
          'side': 'client',
          'invited': false,
          'attended': null,
        },
        {
          'name': 'Theo',
          'role': null,
          'side': 'internal',
          'invited': true,
          'attended': null,
        },
      ],
    });
  });

  test('editing a client sends only what changed', () async {
    final api = DemoApi();
    final store = LiveStore(Session(api));
    await store.refresh();
    Future<void> edit(String name, String? phone) => store.editClient(
      store.clients.single,
      name: name,
      contactName: 'Rosa',
      contactPhone: phone,
    );
    await edit('Juniper Lane', '+1 202 555 0143');
    expect(api.sent, isEmpty);
    await edit('Juniper', '+1 202 555 0143');
    expect(api.sent.last, {'version': 3, 'name': 'Juniper'});
    await edit('Juniper Lane', null);
    expect(api.sent.last, {'version': 3, 'contactPhone': null});
  });

  test('only a past demo says that it was already held', () async {
    final api = DemoApi();
    final store = LiveStore(Session(api));
    await store.refresh();
    for (final held in [false, true]) {
      await store.createDemo(
        title: 'Report walkthrough',
        projectId: 'p1',
        ownerId: 'maya',
        startsAt: DateTime(2026, 12, 20, 9),
        minutes: 30,
        agenda: ['Filters'],
        clientPeople: ['Rosa'],
        alreadyHeld: held,
      );
      expect((api.sent.last as Map)['alreadyHeld'], held ? true : null);
    }
  });
}
