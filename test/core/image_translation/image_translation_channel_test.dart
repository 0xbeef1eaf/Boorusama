// Flutter imports:
import 'package:flutter/services.dart';

// Package imports:
import 'package:flutter_test/flutter_test.dart';

// Project imports:
import 'package:boorusama/core/image_translation/providers.dart';
import 'package:boorusama/core/image_translation/types.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('image_translation');

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null);
  });

  test(
    'returns unsupported capabilities when platform channel is missing',
    () async {
      const service = MethodChannelImageTranslationService();

      final capabilities = await service.getCapabilities();

      expect(capabilities.isSupported, isFalse);
      expect(capabilities.canTranslate, isFalse);
    },
  );

  test('parses platform capabilities payload', () async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getCapabilities') {
            return {
              'isSupported': true,
              'primaryEngine': 'geminiNano',
              'primaryModelStatus': 'downloadable',
              'fallbackEngine': 'mlKitTranslate',
              'fallbackAvailable': true,
            };
          }
          return null;
        });

    const service = MethodChannelImageTranslationService();
    final capabilities = await service.getCapabilities();

    expect(capabilities.isSupported, isTrue);
    expect(capabilities.primaryEngine, OnDeviceTranslationEngine.geminiNano);
    expect(
      capabilities.primaryModelStatus,
      OnDeviceModelStatus.downloadable,
    );
    expect(
      capabilities.fallbackEngine,
      OnDeviceTranslationEngine.mlKitTranslate,
    );
    expect(capabilities.fallbackAvailable, isTrue);
    expect(capabilities.canTranslate, isTrue);
  });

  test(
    'preserves primary unavailability reason even when fallback is available',
    () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getCapabilities') {
              return {
                'isSupported': true,
                'primaryEngine': 'geminiNano',
                'primaryModelStatus': 'unavailable',
                'fallbackEngine': 'mlKitTranslate',
                'fallbackAvailable': true,
                'unsupportedReason':
                    'GenAiException(code=606): FEATURE_NOT_FOUND',
              };
            }
            return null;
          });

      const service = MethodChannelImageTranslationService();
      final capabilities = await service.getCapabilities();

      expect(capabilities.isSupported, isTrue);
      expect(capabilities.fallbackAvailable, isTrue);
      expect(capabilities.isPrimaryReady, isFalse);
      expect(
        capabilities.unsupportedReason,
        'GenAiException(code=606): FEATURE_NOT_FOUND',
      );
    },
  );

  test('parses translated blocks and drops invalid entries', () async {
    MethodCall? capturedCall;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          capturedCall = call;
          return {
            'engine': 'appleIntelligence',
            'targetLanguage': 'en-US',
            'imageWidth': 800,
            'imageHeight': 1200,
            'blocks': [
              {
                'left': 0.1,
                'top': 0.2,
                'width': 0.3,
                'height': 0.1,
                'originalText': 'こんにちは',
                'translatedText': 'Hello',
                'sourceLanguage': 'ja',
                'isVertical': true,
              },
              {
                'left': 0.1,
                'top': 0.2,
                'width': 0,
                'height': 0.1,
                'originalText': 'invalid',
                'translatedText': 'invalid',
              },
              {
                'left': 0.1,
                'top': 0.2,
                'width': 0.2,
                'height': 0.1,
                'originalText': 'empty translation',
                'translatedText': '   ',
              },
            ],
          };
        });

    const service = MethodChannelImageTranslationService();
    final result = await service.translateImage(
      imagePath: '/tmp/sample.jpg',
      targetLanguage: 'en-US',
      targetLanguageName: 'English',
      preferredEngine: OnDeviceTranslationEnginePreference.auto,
    );

    expect(capturedCall?.method, 'translateImage');
    expect(capturedCall?.arguments, {
      'imagePath': '/tmp/sample.jpg',
      'targetLanguage': 'en-US',
      'targetLanguageName': 'English',
      'preferredEngine': 'auto',
    });
    expect(result.engine, OnDeviceTranslationEngine.appleIntelligence);
    expect(result.aspectRatio, closeTo(800 / 1200, 0.0001));
    expect(result.blocks.length, 1);
    expect(result.blocks.first.translatedText, 'Hello');
    expect(result.blocks.first.isVertical, isTrue);
  });

  final errorCases = [
    (code: 'UNSUPPORTED', expected: ImageTranslationErrorCode.unsupported),
    (
      code: 'MODEL_NOT_DOWNLOADED',
      expected: ImageTranslationErrorCode.modelNotDownloaded,
    ),
    (
      code: 'MODEL_DOWNLOAD_FAILED',
      expected: ImageTranslationErrorCode.modelDownloadFailed,
    ),
    (
      code: 'IMAGE_DECODE_FAILED',
      expected: ImageTranslationErrorCode.imageDecodeFailed,
    ),
    (
      code: 'TRANSLATION_FAILED',
      expected: ImageTranslationErrorCode.translationFailed,
    ),
    (
      code: 'INVALID_ARGUMENTS',
      expected: ImageTranslationErrorCode.invalidArguments,
    ),
  ];

  for (final c in errorCases) {
    test('maps platform error ${c.code} to typed exception', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (_) {
            throw PlatformException(code: c.code, message: 'failed');
          });

      const service = MethodChannelImageTranslationService();

      await expectLater(
        () => service.translateImage(
          imagePath: '/tmp/sample.jpg',
          targetLanguage: 'en-US',
          targetLanguageName: 'English',
          preferredEngine: OnDeviceTranslationEnginePreference.auto,
        ),
        throwsA(
          isA<ImageTranslationException>().having(
            (e) => e.code,
            'code',
            c.expected,
          ),
        ),
      );
    });
  }
}
