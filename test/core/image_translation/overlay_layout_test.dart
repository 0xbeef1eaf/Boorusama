// Flutter imports:
import 'package:flutter/painting.dart';

// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/image_translation/types.dart';

void main() {
  test(
    'maps normalized coordinates into container bounds and clamps edges',
    () {
      const block = TranslatedTextBlock(
        left: 0.9,
        top: 0.9,
        width: 0.2,
        height: 0.2,
        originalText: 'こんにちは',
        translatedText: 'Hello',
      );

      final rect = computeTranslationOverlayRect(
        block: block,
        containerSize: const Size(400, 600),
        targetLanguage: 'en-US',
      );

      expect(rect.left, greaterThanOrEqualTo(0));
      expect(rect.top, greaterThanOrEqualTo(0));
      expect(rect.right, lessThanOrEqualTo(400));
      expect(rect.bottom, lessThanOrEqualTo(600));
    },
  );

  test('expands narrow vertical bubbles horizontally for readability', () {
    const verticalBubble = TranslatedTextBlock(
      left: 0.5,
      top: 0.2,
      width: 0.04,
      height: 0.35,
      originalText: 'おはよう',
      translatedText: 'Good morning!',
      isVertical: true,
    );

    final rect = computeTranslationOverlayRect(
      block: verticalBubble,
      containerSize: const Size(400, 600),
      targetLanguage: 'en-US',
    );

    expect(rect.width, greaterThan(0.04 * 400 + 4));
    expect(rect.width, lessThanOrEqualTo(400 * 0.42));
  });

  test('font size scales down for dense text in compact boxes', () {
    final shortFont = computeOverlayFontSize(
      text: 'Hi',
      boxSize: const Size(120, 60),
    );
    final longFont = computeOverlayFontSize(
      text: 'This is a much longer translated sentence inside a smaller box.',
      boxSize: const Size(80, 36),
    );

    expect(shortFont, greaterThan(longFont));
    expect(longFont, greaterThanOrEqualTo(8));
  });

  test('nudges overlapping stacked boxes apart vertically within bounds', () {
    const topBlock = TranslatedTextBlock(
      left: 0.2,
      top: 0.2,
      width: 0.4,
      height: 0.1,
      originalText: '上',
      translatedText: 'Top line',
    );
    const bottomBlock = TranslatedTextBlock(
      left: 0.2,
      top: 0.25,
      width: 0.4,
      height: 0.1,
      originalText: '下',
      translatedText: 'Bottom line',
    );

    final layouts = computeTranslationOverlayLayouts(
      blocks: const [topBlock, bottomBlock],
      containerSize: const Size(400, 400),
      targetLanguage: 'en-US',
    );

    expect(layouts.length, 2);
    expect(layouts[1].rect.top, greaterThanOrEqualTo(layouts[0].rect.bottom));
    expect(layouts[1].rect.bottom, lessThanOrEqualTo(400));
  });

  test('returns empty layout when container has zero size', () {
    const block = TranslatedTextBlock(
      left: 0.1,
      top: 0.1,
      width: 0.2,
      height: 0.1,
      originalText: 'テスト',
      translatedText: 'Test',
    );

    expect(
      computeTranslationOverlayLayouts(
        blocks: const [block],
        containerSize: Size.zero,
        targetLanguage: 'en-US',
      ),
      isEmpty,
    );
  });
}
