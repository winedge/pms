import 'dart:async';

import 'package:flutter/foundation.dart';

import '../api/client.dart';

enum SessionState { loading, signedOut, signedIn, offline, updateRequired }

class Me {
  Me.fromJson(Map<String, dynamic> j)
    : id = j['id'],
      name = j['name'],
      email = j['email'],
      role = j['role'],
      warRooms = j['warRooms'] ?? false;
  final String id, name, email, role;

  /// Whether this person may use the War Rooms at all.
  final bool warRooms;
}

/// Who is signed in on this device.
class Session extends ChangeNotifier {
  Session(this.api);
  final ApiClient api;

  SessionState state = SessionState.loading;
  Me? me;

  Future<void> restore() async {
    _set(SessionState.loading);
    unawaited(api.endSignedOut());
    try {
      if (!await api.restore()) return _set(SessionState.signedOut);
      await _loadMe();
    } on ApiException catch (e) {
      if (e.endsSession) return signOut();
      _set(
        e.code == 'APP_UPDATE_REQUIRED'
            ? SessionState.updateRequired
            : SessionState.offline,
      );
    } catch (e) {
      // Unreadable secure storage, for example after restoring a backup.
      debugPrint('The saved session could not be read: ${e.runtimeType}');
      await signOut();
    }
  }

  /// Throws an [ApiException] with a message for the user when it fails.
  Future<void> signIn(String email, String password) async {
    await api.login(email.trim(), password);
    await _loadMe();
  }

  Future<void> _loadMe() async {
    me = Me.fromJson(await api.request('GET', '/me'));
    _set(SessionState.signedIn);
  }

  Future<void> signOut() async {
    me = null;
    _set(SessionState.signedOut);
    await api.logout();
  }

  /// Throws an [ApiException] when the password is wrong, or when this person
  /// can't leave yet. The server has already ended every sign-in, so nothing
  /// else is sent.
  Future<void> deleteAccount(String password) async {
    try {
      await api.request('POST', '/auth/delete-account', {
        'currentPassword': password,
      });
    } on ApiException catch (e) {
      if (ended(e)) return;
      rethrow;
    }
    await api.clear();
    me = null;
    _set(SessionState.signedOut);
  }

  /// Handles an error that ends or stops the session. False for other errors.
  bool ended(ApiException e) {
    if (e.endsSession) {
      if (state == SessionState.signedIn) signOut();
      return true;
    }
    if (e.code != 'APP_UPDATE_REQUIRED') return false;
    _set(SessionState.updateRequired);
    return true;
  }

  void _set(SessionState s) {
    state = s;
    notifyListeners();
  }
}
