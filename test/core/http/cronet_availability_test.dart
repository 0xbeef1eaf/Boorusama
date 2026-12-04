// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/bootstrap/production_boorusama_bootstrap.dart';

void main() {
  test(
    'returns true without probing Play Services when Android FOSS bundles embedded Cronet',
    () async {
      var loaderCalled = false;

      final available = await resolveAndroidCronetAvailability(
        isAndroidPlatform: true,
        isFossBuild: true,
        hasEmbeddedCronet: true,
        cronetAvailabilityLoader: () async {
          loaderCalled = true;
          return false;
        },
      );

      expect(available, isTrue);
      expect(loaderCalled, isFalse);
    },
  );

  final cases = [
    (
      name: 'returns false on Android FOSS when embedded Cronet is absent',
      isAndroidPlatform: true,
      isFossBuild: true,
      hasEmbeddedCronet: false,
      loaderResult: true,
      expected: false,
    ),
    (
      name: 'returns false on non-Android platforms even with embedded flag',
      isAndroidPlatform: false,
      isFossBuild: true,
      hasEmbeddedCronet: true,
      loaderResult: true,
      expected: false,
    ),
    (
      name:
          'returns true on standard Android when Play Services Cronet is ready',
      isAndroidPlatform: true,
      isFossBuild: false,
      hasEmbeddedCronet: false,
      loaderResult: true,
      expected: true,
    ),
    (
      name: 'returns false on standard Android when Play Services Cronet is unavailable',
      isAndroidPlatform: true,
      isFossBuild: false,
      hasEmbeddedCronet: false,
      loaderResult: false,
      expected: false,
    ),
    (
      name: 'returns false on standard Android when no loader is provided',
      isAndroidPlatform: true,
      isFossBuild: false,
      hasEmbeddedCronet: false,
      loaderResult: null,
      expected: false,
    ),
  ];

  for (final c in cases) {
    test(c.name, () async {
      final available = await resolveAndroidCronetAvailability(
        isAndroidPlatform: c.isAndroidPlatform,
        isFossBuild: c.isFossBuild,
        hasEmbeddedCronet: c.hasEmbeddedCronet,
        cronetAvailabilityLoader: switch (c.loaderResult) {
          final bool value => () async => value,
          null => null,
        },
      );

      expect(available, c.expected);
    });
  }
}
