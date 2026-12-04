// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:boorusama/core/image_translation/types.dart';
import 'package:boorusama/core/settings/types.dart';

void main() {
  test('existing settings without image translation data default cleanly', () {
    final settings = Settings.fromJson(
      Settings.defaultSettings.toJson()..remove('imageTranslation'),
    );

    expect(settings.imageTranslation.enabled, isTrue);
    expect(settings.imageTranslation.targetLanguage, isNull);
    expect(settings.imageTranslation.autoTranslate, isFalse);
    expect(
      settings.imageTranslation.overlayStyle,
      ImageTranslationOverlayStyle.inline,
    );
    expect(
      settings.imageTranslation.preferredEngine,
      OnDeviceTranslationEnginePreference.auto,
    );
  });

  final roundTripCases = [
    (
      name: 'inline style and automatic engine with custom target language',
      value: const ImageTranslationSettings(
        targetLanguage: 'es-ES',
        autoTranslate: true,
      ),
    ),
    (
      name: 'disabled feature with highlight boxes and offline engine',
      value: const ImageTranslationSettings(
        enabled: false,
        overlayStyle: ImageTranslationOverlayStyle.box,
        preferredEngine: OnDeviceTranslationEnginePreference.offlineTranslator,
      ),
    ),
    (
      name: 'on-device AI only preference with Japanese target',
      value: const ImageTranslationSettings(
        targetLanguage: 'ja-JP',
        preferredEngine: OnDeviceTranslationEnginePreference.llmOnly,
      ),
    ),
  ];

  for (final c in roundTripCases) {
    test('image translation settings round trip with ${c.name}', () {
      final saved = Settings.defaultSettings.copyWith(
        imageTranslation: c.value,
      );
      final restored = Settings.fromJson(saved.toJson());

      expect(restored.imageTranslation, c.value);
    });
  }

  final malformedInputs = <({String name, dynamic raw})>[
    (name: 'non-map value', raw: 'invalid'),
    (
      name: 'wrong field types',
      raw: {
        'enabled': 'yes',
        'targetLanguage': '   ',
        'autoTranslate': 123,
        'overlayStyle': 'unknown',
        'preferredEngine': 99,
      },
    ),
  ];

  for (final c in malformedInputs) {
    test('malformed settings input with ${c.name} falls back to defaults', () {
      final parsed = ImageTranslationSettings.parse(c.raw);

      expect(parsed, ImageTranslationSettings.defaultValue);
    });
  }

  test('clearing target language restores follow-app-language mode', () {
    const initial = ImageTranslationSettings(targetLanguage: 'fr-FR');
    final cleared = initial.copyWith(targetLanguage: () => null);

    expect(cleared.targetLanguage, isNull);
  });
}
