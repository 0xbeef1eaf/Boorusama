// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:material_ui/material_ui.dart';

// Project imports:
import 'package:boorusama/core/image_translation/providers.dart';
import 'package:boorusama/core/image_translation/types.dart';
import 'package:boorusama/core/image_translation/widgets.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';

const _imageUrl = 'https://example.com/comic.png';

Widget _buildOverlayHarness({
  required ImageTranslationStatus status,
  required Settings settings,
  ValueChanged<bool>? onOverlayVisibleChanged,
}) {
  return ProviderScope(
    overrides: [
      settingsProvider.overrideWithValue(settings),
      imageTranslationForUrlProvider(_imageUrl).overrideWithValue(status),
    ],
    child: BooruLocalization(
      child: MaterialApp(
        builder: (context, child) => KurumiTheme(
          data: KurumiThemeData.fromMaterial(Theme.of(context)),
          child: child!,
        ),
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 400,
              height: 400,
              child: Stack(
                children: [
                  const Positioned.fill(child: SizedBox.expand()),
                  PostImageTranslationOverlay(
                    imageUrl: _imageUrl,
                    onOverlayVisibleChanged: onOverlayVisibleChanged,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

ImageTranslationReady _sampleReadyStatus({bool visible = true}) =>
    ImageTranslationReady(
      visible: visible,
      result: const ImageTranslationResult(
        blocks: [
          TranslatedTextBlock(
            left: 0.1,
            top: 0.2,
            width: 0.4,
            height: 0.15,
            originalText: 'おはよう',
            translatedText: 'Good morning',
            sourceLanguage: 'ja',
          ),
        ],
        engine: OnDeviceTranslationEngine.geminiNano,
        targetLanguage: 'en-US',
        imageWidth: 800,
        imageHeight: 800,
      ),
    );

void main() {
  testWidgets('renders inline translated text on top of the image', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildOverlayHarness(
        status: _sampleReadyStatus(),
        settings: Settings.defaultSettings,
      ),
    );
    await tester.pump();

    expect(find.text('Good morning'), findsOneWidget);
  });

  testWidgets('hides translated text overlay when visibility is disabled', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildOverlayHarness(
        status: _sampleReadyStatus(visible: false),
        settings: Settings.defaultSettings,
      ),
    );
    await tester.pump();

    expect(find.text('Good morning'), findsNothing);
  });

  testWidgets('hides inline text when highlight box mode is selected', (
    tester,
  ) async {
    await tester.pumpWidget(
      _buildOverlayHarness(
        status: _sampleReadyStatus(),
        settings: Settings.defaultSettings.copyWith(
          imageTranslation: const ImageTranslationSettings(
            overlayStyle: ImageTranslationOverlayStyle.box,
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Good morning'), findsNothing);
  });

  testWidgets(
    'tapping a translated region opens the inspection popover with original text',
    (tester) async {
      final visibilityEvents = <bool>[];

      await tester.pumpWidget(
        _buildOverlayHarness(
          status: _sampleReadyStatus(),
          settings: Settings.defaultSettings,
          onOverlayVisibleChanged: visibilityEvents.add,
        ),
      );
      await tester.pump();

      await tester.tap(find.text('Good morning'));
      await tester.pumpAndSettle();

      expect(find.text('おはよう'), findsOneWidget);
      expect(visibilityEvents, contains(true));
    },
  );
}
