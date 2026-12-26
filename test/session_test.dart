import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:accentrix_pms/api/client.dart';
import 'package:accentrix_pms/data/models.dart';
import 'package:accentrix_pms/data/push.dart';
import 'package:accentrix_pms/data/session.dart';
import 'package:accentrix_pms/ui/login.dart';
import 'package:accentrix_pms/ui/theme.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

/// A small stand-in for the server, with its refresh-token rules.
class FakeServer {
  late HttpServer http;
  int refreshes = 0;
  String refresh = 'r0', access = 'a0';
  Completer<void>? hold;
  final paths = <String>[];
  final keys = <String?>[];
  final platforms = <Object?>[];
  bool dropReply = false;

  Future<Uri> start() async {
    http = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    http.listen(_answer);
    return Uri.parse('http://127.0.0.1:${http.port}/api/v1');
  }

  Future<void> _answer(HttpRequest q) async {
    final text = await utf8.decodeStream(q);
    final body = text.isEmpty ? null : jsonDecode(text);
    final path = q.uri.path.replaceFirst('/api/v1', '');
    paths.add(path);
    var status = 200;
    Object? reply;
    void fail(int s, String code) {
      status = s;
      reply = {
        'error': {'code': code, 'message': 'Message for $code'},
      };
    }

    Object tokens() => {'accessToken': access, 'refreshToken': refresh};
    if (path == '/auth/login') {
      body['password'] == 'right'
          ? reply = tokens()
          : fail(401, 'INVALID_CREDENTIALS');
    } else if (path == '/auth/refresh') {
      await hold?.future;
      if (body['refreshToken'] == refresh) {
        refreshes++;
        refresh = 'r$refreshes';
        access = 'a$refreshes';
        reply = tokens();
      } else {
        fail(401, 'SESSION_REVOKED');
      }
    } else if (q.headers.value('Authorization') != 'Bearer $access') {
      fail(401, 'UNAUTHENTICATED');
    } else if (path == '/me') {
      reply = {'id': 'u1', 'name': 'Maya Rao', 'email': 'm', 'role': 'lead'};
    } else if (path == '/auth/delete-account' &&
        body['currentPassword'] != 'right') {
      fail(401, 'INVALID_CREDENTIALS');
    } else {
      status = 204;
      if (path.startsWith('/devices/')) platforms.add(body['platform']);
      keys.add(q.headers.value('Idempotency-Key'));
      if (dropReply) {
        (await q.response.detachSocket(writeHeaders: false)).destroy();
        return;
      }
    }
    q.response.statusCode = status;
    if (reply != null) q.response.write(jsonEncode(reply));
    await q.response.close();
  }
}

void main() {
  const storage = FlutterSecureStorage();
  late FakeServer server;
  late Session session;

  setUp(() async {
    // The test framework replaces HttpClient with one that never connects.
    HttpOverrides.global = null;
    FlutterSecureStorage.setMockInitialValues({});
    server = FakeServer();
    session = Session(ApiClient(await server.start()));
  });
  tearDown(() => server.http.close(force: true));

  Future<String?> saved() => storage.read(key: 'refresh_token');

  test('the app version matches pubspec.yaml', () {
    final spec = File('pubspec.yaml').readAsStringSync();
    expect(spec, contains('version: $appVersion+'));
  });

  test('signs in, remembers the session, and signs out', () async {
    await session.restore();
    expect(session.state, SessionState.signedOut);
    await session.signIn(' maya@example.test ', 'right');
    expect(session.me!.name, 'Maya Rao');
    expect(await saved(), 'r0');

    final again = Session(ApiClient(session.api.baseUrl));
    await again.restore();
    expect(again.state, SessionState.signedIn);
    expect(await saved(), 'r1');

    await again.signOut();
    expect(again.me, isNull);
    expect(await saved(), isNull);
    expect(server.paths.last, '/auth/logout');
  });

  test('an offline sign-out reaches the server later', () async {
    await session.signIn('m', 'right');
    final port = server.http.port;
    await server.http.close(force: true);
    await session.signOut();
    expect(await saved(), isNull);
    expect(await storage.read(key: 'signed_out_token'), 'r0');

    server.http = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    server.http.listen(server._answer);
    final again = Session(ApiClient(session.api.baseUrl));
    await again.restore();
    expect(again.state, SessionState.signedOut);
    for (var i = 0; i < 100 && server.paths.last != '/auth/logout'; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
    expect(server.paths.last, '/auth/logout');
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(await storage.read(key: 'signed_out_token'), isNull);
  });

  test('deleting the account needs the password, then signs out', () async {
    await session.signIn('m', 'right');
    await expectLater(
      session.deleteAccount('wrong'),
      throwsA(isA<ApiException>()),
    );
    expect(session.state, SessionState.signedIn);
    expect(await saved(), 'r0');
    expect(server.refreshes, 0);

    await session.deleteAccount('right');
    expect(session.state, SessionState.signedOut);
    expect(await saved(), isNull);
    expect(server.paths.last, '/auth/delete-account');
  });

  test('a wrong password keeps you signed out', () async {
    await expectLater(
      session.signIn('maya@example.test', 'wrong'),
      throwsA(
        isA<ApiException>().having(
          (e) => e.code,
          'code',
          'INVALID_CREDENTIALS',
        ),
      ),
    );
    expect(await saved(), isNull);
    expect(server.refreshes, 0);
  });

  test('requests sent together share one refresh', () async {
    await session.signIn('m', 'right');
    server.access = 'expired';
    await Future.wait([
      for (var i = 0; i < 5; i++) session.api.request('GET', '/me'),
    ]);
    expect(server.refreshes, 1);
  });

  test('a revoked session signs out and is forgotten', () async {
    await session.signIn('m', 'right');
    server.refresh = 'someone-else';
    final again = Session(ApiClient(session.api.baseUrl));
    await again.restore();
    expect(again.state, SessionState.signedOut);
    expect(await saved(), isNull);
  });

  test(
    'signing out during a refresh does not bring the session back',
    () async {
      await session.signIn('m', 'right');
      server
        ..access = 'expired'
        ..hold = Completer();
      final pending = session.api.request('GET', '/me');
      final failed = expectLater(pending, throwsA(isA<ApiException>()));
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await session.api.clear();
      server.hold!.complete();
      await failed;
      expect(await saved(), isNull);
    },
  );

  test('no connection keeps the session for later', () async {
    await session.signIn('m', 'right');
    await server.http.close(force: true);
    final again = Session(ApiClient(session.api.baseUrl));
    await again.restore();
    expect(again.state, SessionState.offline);
    expect(await saved(), 'r0');
  });

  test('a POST without a reply keeps its key when it is sent again', () async {
    await session.signIn('m', 'right');
    Future<void> send(String text) =>
        session.api.request('POST', '/comments', {'text': text});
    server.dropReply = true;
    await expectLater(send('Hi'), throwsA(isA<ApiException>()));
    server.dropReply = false;
    await send('Hi');
    await send('Hi');
    await send('Other');
    final [lost, again, fresh, other] = server.keys;
    expect(again, lost);
    expect({lost, fresh, other}, hasLength(3));
  });

  test('a phone is registered with the same ID every time', () async {
    await session.signIn('m', 'right');
    await registerDevice(session.api, 'token-1');
    await registerDevice(session.api, 'token-2');
    final sent = server.paths.where((p) => p.startsWith('/devices/')).toList();
    expect(sent, hasLength(2));
    expect(sent.first, sent.last);
  });

  test('a phone is registered as what it is', () async {
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    await session.signIn('m', 'right');
    for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
      debugDefaultTargetPlatformOverride = platform;
      await registerDevice(session.api, 'token');
    }
    expect(server.platforms, ['android', 'ios']);
  });

  test('a notification leads to its record, or nowhere if it is unclear', () {
    expect(recordOf({'targetType': 'task', 'targetId': 'x'}), (
      RecordType.task,
      'x',
    ));
    expect(recordOf({'targetType': 'payroll', 'targetId': 'x'}), isNull);
    expect(recordOf({'targetType': 'task'}), isNull);
    expect(recordOf({}), isNull);
  });

  for (final still in [true, false]) {
    testWidgets('a refused sign-in says why (reduced motion: $still)', (
      tester,
    ) async {
      HttpOverrides.global = null;
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          FakeAccessibilityFeatures(disableAnimations: still);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        MaterialApp(theme: buildTheme(), home: LoginPage(session)),
      );
      await tester.pump(const Duration(seconds: 1));
      await tester.enterText(find.byType(TextFormField).first, 'm');
      await tester.enterText(find.byType(TextFormField).last, 'wrong');
      await tester.tap(find.text('Sign in'));
      for (var i = 0; i < 20; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(find.text('Message for INVALID_CREDENTIALS'), findsOneWidget);
      expect(find.text('Sign in'), findsOneWidget);
      // Lets the idle connection close.
      await tester.pump(const Duration(seconds: 30));
    });
  }

  for (final (size, scale) in [
    (const Size(390, 844), 1.0),
    (const Size(320, 640), 2.0),
  ]) {
    testWidgets('the sign-in page fits ${size.width} wide at $scale text', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        MaterialApp(theme: buildTheme(), home: LoginPage(session)),
      );
      await tester.ensureVisible(find.text('Sign in'));
      await tester.tap(find.text('Sign in'));
      await tester.pump();
      expect(find.text('Please fill this in'), findsNWidgets(2));
    });
  }
}
