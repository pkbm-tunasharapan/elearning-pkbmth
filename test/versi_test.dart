import 'dart:io';

import 'package:elearning_staf/config.dart';
import 'package:flutter_test/flutter_test.dart';

/// Versi yang tampil, tercatat di telemetri, dan dibandingkan dengan rilis terbaru harus sama dengan versi rilisnya.
void main() {
  test('kVersi sama dengan versi di pubspec.yaml', () {
    final v = RegExp(r'^version:\s*([\d.]+)', multiLine: true).firstMatch(File('pubspec.yaml').readAsStringSync())!.group(1);
    expect(kVersi, v, reason: 'Samakan kVersi di lib/config.dart dengan pubspec.yaml');
  });
}
