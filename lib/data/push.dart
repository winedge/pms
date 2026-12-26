import 'dart:async';
import 'dart:math';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../api/client.dart';
import 'models.dart';

/// The record a notification is about, or null if it can't be read.
(RecordType, String)? recordOf(Map<String, dynamic> data) {
  final type = RecordType.values.asNameMap()[data['targetType']];
  final id = data['targetId'];
  return type == null || id is! String || id.isEmpty ? null : (type, id);
}

/// A notification that arrived while the app is open.
typedef PushMessage = ({
  String text,
  String? type,
  (RecordType, String)? record,
});

/// Registers this phone for one sign-in. Signing out ends the session, and the
/// server sends nothing to a phone whose session has ended.
class Push {
  Push(this._api, {required this.onMessage, required this.onOpen});
  final ApiClient _api;

  /// A notification arrived while the app is open. The phone shows none then.
  final void Function(PushMessage) onMessage;

  /// The user tapped a notification.
  final void Function((RecordType, String) record) onOpen;

  final _listening = <StreamSubscription<Object?>>[];
  bool _stopped = false;

  /// The token that is registered or being sent.
  String? _token;

  /// Never throws: the app works without notifications.
  Future<void> start() async {
    try {
      if (Firebase.apps.isEmpty) await Firebase.initializeApp();
      final messaging = FirebaseMessaging.instance;
      if (_stopped) return;
      _listening.addAll([
        FirebaseMessaging.onMessage.listen(
          (m) => onMessage((
            text: m.notification?.body ?? 'You have a new notification',
            type: m.data['type'] as String?,
            record: recordOf(m.data),
          )),
        ),
        FirebaseMessaging.onMessageOpenedApp.listen(_opened),
        // ignore: deprecated_member_use
        messaging.onTokenRefresh.listen(
          (token) => _register(token).catchError(_report),
        ),
      ]);
      final first = await messaging.getInitialMessage();
      if (first != null && !_stopped) _opened(first);
      await messaging.requestPermission();
    } catch (e) {
      _report(e);
    }
    await register();
  }

  /// Called again when the app is reopened, in case it was offline before.
  Future<void> register() async {
    if (_token != null || _stopped || Firebase.apps.isEmpty) return;
    try {
      // shortcut: uses the older push token, which the server sends to; move to
      // register() once the server can send to installation IDs.
      // ignore: deprecated_member_use
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && !_stopped) await _register(token);
    } catch (e) {
      _report(e);
    }
  }

  void stop() {
    _stopped = true;
    for (final s in _listening) {
      s.cancel();
    }
  }

  void _opened(RemoteMessage m) {
    if (recordOf(m.data) case final record?) onOpen(record);
  }

  static void _report(Object e) =>
      debugPrint('Notifications are not set up: ${e.runtimeType}');

  Future<void> _register(String token) async {
    // A new token arrives twice at once: as the answer and as a change.
    if (token == _token) return;
    _token = token;
    try {
      await registerDevice(_api, token);
    } catch (_) {
      _token = null;
      rethrow;
    }
  }
}

Future<void> registerDevice(ApiClient api, String token) async {
  const storage = FlutterSecureStorage();
  const key = 'installation_id';
  var id = await storage.read(key: key);
  if (id == null) {
    id = newUuid(Random.secure());
    await storage.write(key: key, value: id);
  }
  await api.request('PUT', '/devices/$id', {
    'platform': defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android',
    'pushToken': token,
    'appVersion': appVersion,
  });
}
