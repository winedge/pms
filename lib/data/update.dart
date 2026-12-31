import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:in_app_update/in_app_update.dart';

import '../api/client.dart';
import '../brand.dart';

/// The App Store page of a newer version. Google Play shows its own screen.
final storeUpdate = ValueNotifier<Uri?>(null);

/// Asks the store at every start, and once a day when the app stays open.
void watchForUpdates() {
  var last = DateTime.now();
  _check();
  AppLifecycleListener(
    onResume: () {
      if (DateTime.now().difference(last).inHours < 24) return;
      last = DateTime.now();
      _check();
    },
  );
}

/// Never throws: the app works without it. Google Play refuses, for example,
/// when the app was installed from a file.
Future<void> _check() async {
  try {
    if (Platform.isAndroid) {
      final info = await InAppUpdate.checkForUpdate();
      final waiting =
          info.updateAvailability == UpdateAvailability.updateAvailable ||
          info.updateAvailability ==
              UpdateAvailability.developerTriggeredUpdateInProgress;
      if (waiting && info.immediateUpdateAllowed) {
        await InAppUpdate.performImmediateUpdate();
      }
    } else if (Platform.isIOS && !isN2n) {
      storeUpdate.value = newerInAppStore(await _appStoreAnswer());
    }
  } catch (e) {
    debugPrint('Could not check for an update: ${e.runtimeType}');
  }
}

Future<String> _appStoreAnswer() async {
  final http = HttpClient()..connectionTimeout = const Duration(seconds: 10);
  try {
    final request = await http.getUrl(
      Uri.https('itunes.apple.com', '/lookup', {
        'bundleId': 'com.accentrix.pms',
      }),
    );
    final response = await request.close().timeout(const Duration(seconds: 10));
    return await utf8.decodeStream(response);
  } finally {
    http.close();
  }
}

/// The store page if the App Store has a newer version than this app.
Uri? newerInAppStore(String answer, {String current = appVersion}) {
  final results = (jsonDecode(answer) as Map)['results'] as List;
  if (results.isEmpty) return null;
  final {'version': String version, 'trackViewUrl': String page} =
      results.first as Map;
  final there = version.split('.').map(int.parse).toList();
  final here = current.split('.').map(int.parse).toList();
  for (var i = 0; i < there.length; i++) {
    final mine = i < here.length ? here[i] : 0;
    if (there[i] != mine) return there[i] > mine ? Uri.parse(page) : null;
  }
  return null;
}
