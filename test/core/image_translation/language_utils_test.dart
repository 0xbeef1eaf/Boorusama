// Package imports:
import 'package:test/test.dart';

// Project imports:
import 'package:boorusama/core/image_translation/types.dart';

void main() {
  final normalizeCases = [
    (input: 'ar-AA', expected: 'ar'),
    (input: 'zh_TW', expected: 'zh-TW'),
    (input: '  ja-JP  ', expected: 'ja-JP'),
    (input: '', expected: 'en-US'),
    (input: null, expected: 'en-US'),
  ];

  for (final c in normalizeCases) {
    test('normalizes "${c.input}" to "${c.expected}"', () {
      expect(normalizeLanguageTag(c.input), c.expected);
    });
  }

  final targetResolutionCases = [
    (
      name: 'uses explicit override when provided',
      override: 'es-ES',
      appLang: 'ja-JP',
      expected: 'es-ES',
    ),
    (
      name: 'falls back to normalized app language when override is empty',
      override: '  ',
      appLang: 'ar-AA',
      expected: 'ar',
    ),
    (
      name: 'falls back to app language when override is null',
      override: null,
      appLang: 'ko-KR',
      expected: 'ko-KR',
    ),
  ];

  for (final c in targetResolutionCases) {
    test(c.name, () {
      expect(
        resolveEffectiveTargetLanguage(
          overrideLanguage: c.override,
          appLanguage: c.appLang,
        ),
        c.expected,
      );
    });
  }

  final sameLanguageCases = [
    (source: 'en', target: 'en-US', expected: true),
    (source: 'ja-JP', target: 'ja', expected: true),
    (source: 'zh-CN', target: 'zh-TW', expected: false),
    (source: 'zh-Hant', target: 'zh-TW', expected: true),
    (source: 'und', target: 'en-US', expected: false),
    (source: null, target: 'en-US', expected: false),
  ];

  for (final c in sameLanguageCases) {
    test(
      'treats source "${c.source}" and target "${c.target}" as ${c.expected ? 'same' : 'different'}',
      () {
        expect(isSameLanguage(c.source, c.target), c.expected);
      },
    );
  }

  test('filters out empty or trivial same-language blocks only', () {
    const blocks = [
      TranslatedTextBlock(
        left: 0.1,
        top: 0.1,
        width: 0.2,
        height: 0.1,
        originalText: 'こんにちは',
        translatedText: 'Hello',
        sourceLanguage: 'ja',
      ),
      TranslatedTextBlock(
        left: 0.2,
        top: 0.2,
        width: 0.2,
        height: 0.1,
        originalText: 'Hello   world',
        translatedText: 'hello world',
        sourceLanguage: 'en',
      ),
      TranslatedTextBlock(
        left: 0.3,
        top: 0.3,
        width: 0.2,
        height: 0.1,
        originalText: 'OK',
        translatedText: 'OK',
        sourceLanguage: 'ja',
      ),
      TranslatedTextBlock(
        left: 0.4,
        top: 0.4,
        width: 0.2,
        height: 0.1,
        originalText: 'テスト',
        translatedText: '   ',
        sourceLanguage: 'ja',
      ),
    ];

    final filtered = filterDisplayableBlocks(blocks, 'en-US');

    expect(filtered.length, 2);
    expect(filtered[0].translatedText, 'Hello');
    expect(filtered[1].translatedText, 'OK');
  });
}
