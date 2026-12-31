import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('public package metadata is ready for release', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final readme = File('README.md').readAsStringSync();
    final license = File('LICENSE').readAsStringSync();
    final changelog = File('CHANGELOG.md').readAsStringSync();
    expect(pubspec, contains('name: fx_notifications'));
    expect(pubspec, contains('version: 0.2.0'));
    expect(pubspec, contains("publish_to: 'none'"));
    expect(pubspec, contains('https://github.com/GunLabs/framework.git'));
    expect(pubspec, contains('ref: v0.1.0'));
    expect(license, contains('MIT License'));
    expect(license, contains('Copyright (c) 2026 GunLabs'));
    expect(license, isNot(contains('TODO')));
    expect(readme, contains('https://github.com/GunLabs/fx_notifications.git'));
    expect(readme, isNot(contains('packages/notifications')));
    expect(readme, isNot(contains('packages/fx_notifications')));
    expect(readme, isNot(contains('../../')));
    expect(changelog, contains('## 0.1.0'));
    expect(changelog, contains('## 0.2.0'));
  });
}
