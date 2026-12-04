// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:test/test.dart';

// Project imports:
import 'package:boorusama/core/configs/config/types.dart';
import 'package:boorusama/core/image_translation/providers.dart';
import 'package:boorusama/core/image_translation/types.dart';
import 'package:boorusama/core/settings/providers.dart';
import 'package:boorusama/core/settings/types.dart';
import 'package:boorusama/foundation/loggers.dart';

import '../../riverpod_test_utils.dart';

class _RecordingLogger implements Logger {
  final entries = <({String level, String service, String message})>[];

  @override
  String getDebugName() => 'RecordingLogger';

  @override
  void debug(String serviceName, String message, {String? sensitiveMessage}) {
    entries.add((level: 'debug', service: serviceName, message: message));
  }

  @override
  void error(String serviceName, String message, {String? sensitiveMessage}) {
    entries.add((level: 'error', service: serviceName, message: message));
  }

  @override
  void info(String serviceName, String message, {String? sensitiveMessage}) {
    entries.add((level: 'info', service: serviceName, message: message));
  }

  @override
  void verbose(
    String serviceName,
    String message, {
    String? sensitiveMessage,
  }) {
    entries.add((level: 'verbose', service: serviceName, message: message));
  }

  @override
  void warn(String serviceName, String message, {String? sensitiveMessage}) {
    entries.add((level: 'warn', service: serviceName, message: message));
  }
}

class _FakeTranslationService implements OnDeviceImageTranslationService {
  _FakeTranslationService({
    this.onTranslate,
  });

  static const _capabilities = OnDeviceTranslationCapabilities(
    isSupported: true,
    primaryEngine: OnDeviceTranslationEngine.geminiNano,
    primaryModelStatus: OnDeviceModelStatus.available,
    fallbackEngine: OnDeviceTranslationEngine.mlKitTranslate,
    fallbackAvailable: true,
  );

  final Future<ImageTranslationResult> Function({
    required String imagePath,
    required String targetLanguage,
    required String targetLanguageName,
    required OnDeviceTranslationEnginePreference preferredEngine,
  })?
  onTranslate;

  var translateCalls = 0;

  @override
  Future<OnDeviceTranslationCapabilities> getCapabilities() async =>
      _capabilities;

  @override
  Future<OnDeviceTranslationCapabilities> prepareModel({
    OnDeviceTranslationEngine? engine,
  }) async => _capabilities;

  @override
  Future<ImageTranslationResult> translateImage({
    required String imagePath,
    required String targetLanguage,
    required String targetLanguageName,
    required OnDeviceTranslationEnginePreference preferredEngine,
  }) {
    translateCalls++;
    final callback = onTranslate;
    if (callback != null) {
      return callback(
        imagePath: imagePath,
        targetLanguage: targetLanguage,
        targetLanguageName: targetLanguageName,
        preferredEngine: preferredEngine,
      );
    }

    return Future.value(
      ImageTranslationResult(
        blocks: const [
          TranslatedTextBlock(
            left: 0.1,
            top: 0.1,
            width: 0.3,
            height: 0.1,
            originalText: 'おはよう',
            translatedText: 'Good morning',
            sourceLanguage: 'ja',
          ),
        ],
        engine: OnDeviceTranslationEngine.geminiNano,
        targetLanguage: targetLanguage,
        imageWidth: 1000,
        imageHeight: 1500,
      ),
    );
  }
}

BooruConfigAuth _testAuthConfig() => const BooruConfigAuth(
  booruId: 1,
  booruIdHint: 1,
  apiKey: '',
  login: '',
  url: 'https://example.com',
  passHash: null,
  proxySettings: null,
  networkSettings: null,
);

ProviderContainer _createTranslationContainer({
  required OnDeviceImageTranslationService service,
  String? resolvedImagePath = '/tmp/cached_image',
  Settings? settings,
  Logger? logger,
}) {
  return createContainer(
    overrides: [
      onDeviceImageTranslationServiceProvider.overrideWithValue(service),
      imageTranslationFileResolverProvider.overrideWithValue(
        ({
          required ref,
          required config,
          required imageUrl,
          imageCacheManager,
        }) async => resolvedImagePath,
      ),
      settingsProvider.overrideWithValue(settings ?? Settings.defaultSettings),
      if (logger != null) loggerProvider.overrideWithValue(logger),
    ],
  );
}

void main() {
  test(
    'translates image into preferred language and displays blocks',
    () async {
      final service = _FakeTranslationService(
        onTranslate:
            ({
              required imagePath,
              required targetLanguage,
              required targetLanguageName,
              required preferredEngine,
            }) async => ImageTranslationResult(
              blocks: const [
                TranslatedTextBlock(
                  left: 0.1,
                  top: 0.1,
                  width: 0.3,
                  height: 0.1,
                  originalText: 'おはよう',
                  translatedText: 'Buenos días',
                  sourceLanguage: 'ja',
                ),
                TranslatedTextBlock(
                  left: 0.2,
                  top: 0.4,
                  width: 0.2,
                  height: 0.1,
                  originalText: 'Hola',
                  translatedText: 'Hola',
                  sourceLanguage: 'es',
                ),
              ],
              engine: OnDeviceTranslationEngine.geminiNano,
              targetLanguage: targetLanguage,
              imageWidth: 800,
              imageHeight: 1200,
            ),
      );
      final container = _createTranslationContainer(
        service: service,
        settings: Settings.defaultSettings.copyWith(
          language: 'es-ES',
        ),
      );

      const url = 'https://example.com/post1.jpg';
      final status = await container
          .read(imageTranslationProvider.notifier)
          .translate(
            imageUrl: url,
            config: _testAuthConfig(),
          );

      expect(status, isA<ImageTranslationReady>());
      final ready = status as ImageTranslationReady;
      expect(ready.visible, isTrue);
      expect(ready.result.targetLanguage, 'es-ES');
      expect(ready.result.blocks.length, 1);
      expect(ready.result.blocks.first.translatedText, 'Buenos días');
      expect(
        container.read(imageTranslationAspectRatioProvider(url)),
        closeTo(800 / 1200, 0.0001),
      );
    },
  );

  test(
    'transitions to empty state when no translatable text remains',
    () async {
      final service = _FakeTranslationService(
        onTranslate:
            ({
              required imagePath,
              required targetLanguage,
              required targetLanguageName,
              required preferredEngine,
            }) async => ImageTranslationResult(
              blocks: const [
                TranslatedTextBlock(
                  left: 0.1,
                  top: 0.1,
                  width: 0.3,
                  height: 0.1,
                  originalText: 'Hello',
                  translatedText: 'Hello',
                  sourceLanguage: 'en',
                ),
              ],
              engine: OnDeviceTranslationEngine.mlKitTranslate,
              targetLanguage: targetLanguage,
              imageWidth: 500,
              imageHeight: 500,
            ),
      );
      final container = _createTranslationContainer(service: service);

      final status = await container
          .read(imageTranslationProvider.notifier)
          .translate(
            imageUrl: 'https://example.com/english.jpg',
            config: _testAuthConfig(),
          );

      expect(
        status,
        const ImageTranslationEmpty(
          engine: OnDeviceTranslationEngine.mlKitTranslate,
          targetLanguage: 'en-US',
        ),
      );
    },
  );

  test('reports unavailable image error when file resolution fails', () async {
    final service = _FakeTranslationService();
    final container = _createTranslationContainer(
      service: service,
      resolvedImagePath: null,
    );

    final status = await container
        .read(imageTranslationProvider.notifier)
        .translate(
          imageUrl: 'https://example.com/missing.jpg',
          config: _testAuthConfig(),
        );

    expect(
      status,
      const ImageTranslationError(
        code: ImageTranslationErrorCode.imageUnavailable,
      ),
    );
    expect(service.translateCalls, 0);
  });

  test('maps service exceptions to error status', () async {
    final service = _FakeTranslationService(
      onTranslate:
          ({
            required imagePath,
            required targetLanguage,
            required targetLanguageName,
            required preferredEngine,
          }) {
            throw const ImageTranslationException(
              ImageTranslationErrorCode.modelNotDownloaded,
              'Missing language pack',
            );
          },
    );
    final container = _createTranslationContainer(service: service);

    final status = await container
        .read(imageTranslationProvider.notifier)
        .translate(
          imageUrl: 'https://example.com/post2.jpg',
          config: _testAuthConfig(),
        );

    expect(
      status,
      const ImageTranslationError(
        code: ImageTranslationErrorCode.modelNotDownloaded,
        message: 'Missing language pack',
      ),
    );
  });

  test(
    'toggling visibility reuses cached result without re-translating',
    () async {
      final service = _FakeTranslationService();
      final container = _createTranslationContainer(service: service);
      final notifier = container.read(imageTranslationProvider.notifier);
      const url = 'https://example.com/post3.jpg';

      await notifier.translate(imageUrl: url, config: _testAuthConfig());
      notifier.toggleVisibility(url);

      final hidden = container.read(imageTranslationForUrlProvider(url));
      expect(hidden, isA<ImageTranslationReady>());
      expect((hidden as ImageTranslationReady).visible, isFalse);
      expect(container.read(imageTranslationAspectRatioProvider(url)), isNull);

      await notifier.translate(imageUrl: url, config: _testAuthConfig());
      final reshown = container.read(imageTranslationForUrlProvider(url));
      expect((reshown as ImageTranslationReady).visible, isTrue);
      expect(service.translateCalls, 1);
    },
  );

  test('evicts oldest cached translations when exceeding capacity', () async {
    final service = _FakeTranslationService();
    final container = _createTranslationContainer(service: service);
    final notifier = container.read(imageTranslationProvider.notifier);
    final config = _testAuthConfig();

    for (var i = 0; i < 55; i++) {
      await notifier.translate(
        imageUrl: 'https://example.com/post_$i.jpg',
        config: config,
      );
    }

    expect(container.read(imageTranslationProvider).length, 50);
    expect(
      container.read(
        imageTranslationForUrlProvider('https://example.com/post_0.jpg'),
      ),
      const ImageTranslationIdle(),
    );
    expect(
      container.read(
        imageTranslationForUrlProvider('https://example.com/post_54.jpg'),
      ),
      isA<ImageTranslationReady>(),
    );
  });

  test('records translation failure details to debug logger', () async {
    final logger = _RecordingLogger();
    final service = _FakeTranslationService(
      onTranslate:
          ({
            required imagePath,
            required targetLanguage,
            required targetLanguageName,
            required preferredEngine,
          }) {
            throw const ImageTranslationException(
              ImageTranslationErrorCode.translationFailed,
              '[mlkit-translate ja->en] MlKitException: Missing asset',
            );
          },
    );
    final container = _createTranslationContainer(
      service: service,
      logger: logger,
    );

    await container
        .read(imageTranslationProvider.notifier)
        .translate(
          imageUrl: 'https://example.com/logged_error.jpg',
          config: _testAuthConfig(),
        );

    expect(
      logger.entries.any(
        (entry) =>
            entry.level == 'error' &&
            entry.service == 'ImageTranslation' &&
            entry.message.contains('[mlkit-translate ja->en]'),
      ),
      isTrue,
    );
  });
}
