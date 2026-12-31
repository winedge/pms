import 'dart:convert';

import 'package:accentrix_pms/data/update.dart';
import 'package:accentrix_pms/ui/login.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  const page = 'https://apps.apple.com/in/app/accentrix-pms/id6755720171';
  Uri? asked(String store, String mine) => newerInAppStore(
    jsonEncode({
      'results': [
        {'version': store, 'trackViewUrl': page},
      ],
    }),
    current: mine,
  );

  test('only a newer version in the App Store counts', () {
    expect(asked('1.0.10', '1.0.9'), Uri.parse(page));
    expect(asked('1.1', '1.0.9'), Uri.parse(page));
    expect(asked('1.0.3.1', '1.0.3'), Uri.parse(page));
    expect(asked('1.0.3', '1.0.3'), isNull);
    expect(asked('1.0', '1.0.3'), isNull);
    expect(asked('1.0.2', '1.0.3'), isNull);
    expect(newerInAppStore('{"resultCount":0,"results":[]}'), isNull);
  });

  testWidgets('the prompt covers the page until Later', (tester) async {
    var taps = 0;
    await tester.pumpWidget(
      PmsMaterialApp(
        home: Scaffold(
          body: TextButton(onPressed: () => taps++, child: const Text('Page')),
        ),
      ),
    );
    expect(find.text('Update available'), findsNothing);
    storeUpdate.value = Uri.parse(page);
    addTearDown(() => storeUpdate.value = null);
    await tester.pump();
    expect(find.text('Update available'), findsOneWidget);
    await tester.tap(find.text('Page'), warnIfMissed: false);
    expect(taps, 0);
    await tester.tap(find.text('Later'));
    await tester.pump();
    expect(find.text('Update available'), findsNothing);
    await tester.tap(find.text('Page'));
    expect(taps, 1);
  });
}
