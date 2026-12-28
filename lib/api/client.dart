import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Must match the version in pubspec.yaml; a test checks it.
const appVersion = '0.1.10';

/// A failed request. [code] comes from docs/api/contract-v1.md, or is
/// [offline] when the server could not be reached.
class ApiException implements Exception {
  const ApiException(this.code, this.message);
  static const offline = 'OFFLINE';
  final String code, message;

  bool get endsSession =>
      code == 'UNAUTHENTICATED' || code == 'SESSION_REVOKED';

  @override
  String toString() => 'ApiException($code: $message)';
}

/// Talks to the PMS server and keeps the session's tokens. The access token
/// stays in memory; the refresh token is kept in the Keychain or Keystore.
class ApiClient {
  ApiClient(this.baseUrl, {this.timeout = const Duration(seconds: 20)}) {
    if (!kDebugMode && baseUrl.scheme != 'https') {
      throw ArgumentError('The server address must use https.');
    }
  }

  final Uri baseUrl;
  final Duration timeout;

  static const _storage = FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.first_unlock_this_device,
    ),
  );
  static const _key = 'refresh_token';

  /// The refresh token of a sign-out the server hasn't confirmed yet.
  static const _endedKey = 'signed_out_token';
  Timer? _retry;

  final _http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  String? _access, _refresh;

  /// Keys of POST requests that got no reply. The same request sent again
  /// reuses its key, so the server never saves it twice.
  final _unanswered = <String, String>{};
  static final _random = Random.secure();
  Future<void>? _refreshing;

  /// Loads the saved session. False when nobody is signed in on this device.
  Future<bool> restore() async {
    _refresh = await _storage.read(key: _key);
    return _refresh != null;
  }

  Future<void> login(String email, String password) async => _keep(
    await _send('POST', '/auth/login', {
      'email': email,
      'password': password,
      'client': 'mobile',
      'deviceName': Platform.isIOS ? 'iPhone or iPad' : 'Android device',
    }),
  );

  /// Ends the session here first, so a new sign-in is never affected, then on
  /// the server, which also stops this person's notifications on this phone.
  Future<void> logout() async {
    final access = _access, refresh = _refresh;
    await clear();
    if (refresh == null) return;
    await _storage.write(key: _endedKey, value: refresh);
    await endSignedOut(access);
  }

  /// Tells the server about an earlier sign-out, and tries again until it knows.
  // shortcut: retries only while the app runs; use a background job if phones
  // are often signed out offline and then not opened again.
  Future<void> endSignedOut([String? access]) async {
    _retry?.cancel();
    String? refresh;
    Future<void> end(String? token) =>
        _send('POST', '/auth/logout', null, token: token);
    Future<void> renewAndEnd() async {
      final tokens = await _send('POST', '/auth/refresh', {
        'refreshToken': refresh,
      });
      await end(tokens['accessToken']);
    }

    try {
      refresh = await _storage.read(key: _endedKey);
      if (refresh == null) return;
      try {
        await (access == null ? renewAndEnd() : end(access));
      } on ApiException catch (e) {
        if (access == null || e.code != 'UNAUTHENTICATED') rethrow;
        await renewAndEnd();
      }
    } on Exception catch (e) {
      // A session that is already over needs nothing more.
      if (e is! ApiException || !e.endsSession) {
        debugPrint('The server was not told about the sign-out: $e');
        _retry = Timer(const Duration(seconds: 30), endSignedOut);
        return;
      }
    }
    // Someone may have signed in and out again meanwhile.
    if (await _storage.read(key: _endedKey) == refresh) {
      await _storage.delete(key: _endedKey);
    }
  }

  Future<void> clear() async {
    _access = _refresh = null;
    _unanswered.clear();
    await _storage.delete(key: _key);
  }

  /// Sends a signed-in request, renewing the access token once if it expired.
  /// [body] is JSON, or bytes for a file. [raw] returns the reply as bytes.
  Future<dynamic> request(
    String method,
    String path, [
    Object? body,
    bool raw = false,
  ]) async {
    if (method != 'POST') return _signedIn(method, path, body, raw: raw);
    final content = body is Uint8List ? Object.hashAll(body) : jsonEncode(body);
    final sent = '$path $content';
    final key = _unanswered[sent] ??= newUuid(_random);
    try {
      final reply = await _signedIn(method, path, body, key: key);
      _unanswered.remove(sent);
      return reply;
    } on ApiException catch (e) {
      if (e.code != ApiException.offline) _unanswered.remove(sent);
      rethrow;
    }
  }

  Future<dynamic> _signedIn(
    String method,
    String path,
    Object? body, {
    String? key,
    bool raw = false,
  }) async {
    if (_access == null) await _renew();
    final used = _access;
    try {
      return await _send(method, path, body, token: used, key: key, raw: raw);
    } on ApiException catch (e) {
      if (e.code != 'UNAUTHENTICATED') rethrow;
      // Another request may have renewed it already.
      if (_access == used) await _renew();
      return _send(method, path, body, token: _access, key: key, raw: raw);
    }
  }

  /// One renewal at a time: reusing an old refresh token ends the session.
  Future<void> _renew() =>
      _refreshing ??= _doRenew().whenComplete(() => _refreshing = null);

  Future<void> _doRenew() async {
    final used = _refresh;
    if (used == null) {
      throw const ApiException('UNAUTHENTICATED', 'Sign in to continue.');
    }
    final tokens = await _send('POST', '/auth/refresh', {'refreshToken': used});
    // Signed out while waiting: do not bring the session back.
    if (_refresh != used) {
      throw const ApiException('UNAUTHENTICATED', 'Sign in to continue.');
    }
    await _keep(tokens);
  }

  Future<void> _keep(dynamic tokens) async {
    _access = tokens['accessToken'];
    _refresh = tokens['refreshToken'];
    await _storage.write(key: _key, value: _refresh);
  }

  Future<dynamic> _send(
    String method,
    String path,
    Object? body, {
    String? token,
    String? key,
    bool raw = false,
  }) async {
    const offline = ApiException(
      ApiException.offline,
      "Can't reach the server. Check your connection and try again.",
    );
    try {
      // Files can take much longer on a slow connection.
      final limit = raw || body is Uint8List ? timeout * 6 : timeout;
      return await _exchange(
        method,
        path,
        body,
        token,
        key,
        raw,
      ).timeout(limit);
    } on IOException {
      throw offline;
    } on TimeoutException {
      throw offline;
    } on FormatException {
      // Not our JSON, such as a proxy's error page.
      throw offline;
    }
  }

  Future<dynamic> _exchange(
    String method,
    String path,
    Object? body,
    String? token,
    String? key,
    bool raw,
  ) async {
    final request = await _http.openUrl(method, Uri.parse('$baseUrl$path'));
    request.headers.set('X-App-Version', appVersion);
    if (token != null) request.headers.set('Authorization', 'Bearer $token');
    if (key != null) request.headers.set('Idempotency-Key', key);
    if (body is Uint8List) {
      request.headers.contentType = ContentType.binary;
      request.add(body);
    } else if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close();
    final bytes = await consolidateHttpClientResponseBytes(response);
    final ok = response.statusCode < 300;
    if (ok && raw) return bytes;
    final json = bytes.isEmpty ? null : jsonDecode(utf8.decode(bytes));
    if (ok) return json;
    final error = json is Map ? json['error'] : null;
    if (error is! Map) throw const FormatException('Unexpected reply');
    // The messages per field say more than "Check the highlighted fields".
    final fields = error['fields'];
    throw ApiException(
      '${error['code']}',
      fields is Map && fields.isNotEmpty
          ? fields.values.toSet().join(' ')
          : '${error['message']}',
    );
  }
}

/// A random (version 4) UUID.
String newUuid(Random random) {
  final b = List.generate(16, (_) => random.nextInt(256));
  b[6] = b[6] & 0x0f | 0x40;
  b[8] = b[8] & 0x3f | 0x80;
  final hex = [for (final x in b) x.toRadixString(16).padLeft(2, '0')].join();
  return [
    hex.substring(0, 8),
    hex.substring(8, 12),
    hex.substring(12, 16),
    hex.substring(16, 20),
    hex.substring(20),
  ].join('-');
}
