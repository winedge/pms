import 'dart:convert';
import 'dart:io';

import 'package:accentrix_pms/data/store.dart';

PmsStore sampleStore() => PmsStore(
  jsonDecode(File('assets/sample.json').readAsStringSync()),
  clock: () => DateTime(2026, 1, 1, 10),
);
