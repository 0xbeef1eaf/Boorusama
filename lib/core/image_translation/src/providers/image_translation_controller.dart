// Package imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:equatable/equatable.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';

// Project imports:
import '../../../configs/config/types.dart';
import '../data/image_file_resolver.dart';
import '../data/image_translation_channel.dart';
import '../types/image_translation_result.dart';
import '../types/image_translation_settings.dart';
import '../types/language_utils.dart';
import 'image_translation_providers.dart';

const _maxCachedEntries = 50;

typedef ImageTranslationFileResolver = Future<String?> Function({
  required Ref ref,
  required BooruConfigAuth config,
  required String imageUrl,
  ImageCacheManager? imageCacheManager,
});

final imageTranslationFileResolverProvider =
    Provider<ImageTranslationFileResolver>(
      (ref) => resolveLocalImagePathForTranslation,
    );

sealed class ImageTranslationStatus extends Equatable {
  const ImageTranslationStatus();

  @override
  List<Object?> get props => const [];
}

class ImageTranslationIdle extends ImageTranslationStatus {
  const ImageTranslationIdle();
}

class ImageTranslationLoading extends ImageTranslationStatus {
  const ImageTranslationLoading({
    this.downloadingModel = false,
  });

  final bool downloadingModel;

  @override
  List<Object?> get props => [downloadingModel];
}

class ImageTranslationReady extends ImageTranslationStatus {
  const ImageTranslationReady({
    required this.result,
    required this.visible,
  });

  final ImageTranslationResult result;
  final bool visible;

  ImageTranslationReady copyWith({
    ImageTranslationResult? result,
    bool? visible,
  }) => ImageTranslationReady(
    result: result ?? this.result,
    visible: visible ?? this.visible,
  );

  @override
  List<Object?> get props => [result, visible];
}

class ImageTranslationEmpty extends ImageTranslationStatus {
  const ImageTranslationEmpty({
    required this.engine,
    required this.targetLanguage,
  });

  final OnDeviceTranslationEngine engine;
  final String targetLanguage;

  @override
  List<Object?> get props => [engine, targetLanguage];
}

class ImageTranslationError extends ImageTranslationStatus {
  const ImageTranslationError({
    required this.code,
    this.message,
  });

  final ImageTranslationErrorCode code;
  final String? message;

  @override
  List<Object?> get props => [code, message];
}

class ImageTranslationNotifier
    extends Notifier<Map<String, ImageTranslationStatus>> {
  @override
  Map<String, ImageTranslationStatus> build() {
    return {};
  }

  Future<ImageTranslationStatus> translate({
    required String imageUrl,
    required BooruConfigAuth config,
    ImageCacheManager? imageCacheManager,
    String? targetLanguageOverride,
    bool force = false,
  }) async {
    if (imageUrl.isEmpty) {
      const status = ImageTranslationError(
        code: ImageTranslationErrorCode.imageUnavailable,
      );
      _setStatus(imageUrl, status);
      return status;
    }

    final current = state[imageUrl];
    if (current is ImageTranslationLoading) {
      return current;
    }

    final targetLanguage = targetLanguageOverride != null
        ? normalizeLanguageTag(targetLanguageOverride)
        : ref.read(effectiveImageTranslationLanguageProvider);

    if (!force &&
        current is ImageTranslationReady &&
        current.result.targetLanguage == targetLanguage) {
      final visible = current.copyWith(visible: true);
      _setStatus(imageUrl, visible);
      return visible;
    }

    final settings = ref.read(imageTranslationSettingsProvider);
    final capabilities = ref
        .read(onDeviceTranslationCapabilitiesProvider)
        .valueOrNull;
    final mayDownloadPrimary =
        settings.preferredEngine !=
            OnDeviceTranslationEnginePreference.offlineTranslator &&
        capabilities != null &&
        capabilities.isPrimaryDownloadable;

    _setStatus(
      imageUrl,
      ImageTranslationLoading(downloadingModel: mayDownloadPrimary),
    );

    const logService = 'ImageTranslation';
    final logger = tryReadImageTranslationLogger(ref);
    logger?.info(
      logService,
      'Translating image to $targetLanguage '
      '(engine=${settings.preferredEngine.name})',
      sensitiveMessage:
          'Translating $imageUrl to $targetLanguage '
          '(engine=${settings.preferredEngine.name})',
    );

    final fileResolver = ref.read(imageTranslationFileResolverProvider);
    final imagePath = await fileResolver(
      ref: ref,
      config: config,
      imageUrl: imageUrl,
      imageCacheManager: imageCacheManager,
    );

    if (imagePath == null) {
      logger?.warn(
        logService,
        'Image unavailable for translation (cache/download failed)',
        sensitiveMessage: 'Image unavailable: $imageUrl',
      );
      const errorStatus = ImageTranslationError(
        code: ImageTranslationErrorCode.imageUnavailable,
      );
      _setStatus(imageUrl, errorStatus);
      return errorStatus;
    }

    final supportedLanguages = ref.read(supportedLanguagesProvider);
    final targetLanguageName = languageDisplayName(
      targetLanguage,
      supportedLanguages: supportedLanguages,
    );
    final service = ref.read(onDeviceImageTranslationServiceProvider);

    try {
      final rawResult = await service.translateImage(
        imagePath: imagePath,
        targetLanguage: targetLanguage,
        targetLanguageName: targetLanguageName,
        preferredEngine: settings.preferredEngine,
      );

      final displayableBlocks = filterDisplayableBlocks(
        rawResult.blocks,
        rawResult.targetLanguage,
      );

      logger?.info(
        logService,
        'Translated image via ${rawResult.engine.name}: '
        '${displayableBlocks.length}/${rawResult.blocks.length} blocks',
      );

      final nextStatus = displayableBlocks.isEmpty
          ? ImageTranslationEmpty(
              engine: rawResult.engine,
              targetLanguage: rawResult.targetLanguage,
            )
          : ImageTranslationReady(
              result: rawResult.copyWith(blocks: displayableBlocks),
              visible: true,
            );

      _setStatus(imageUrl, nextStatus);
      return nextStatus;
    } on ImageTranslationException catch (e) {
      final detail = e.message ?? 'no detail';
      logger?.error(
        logService,
        'Translation failed (${e.code.name}): $detail',
        sensitiveMessage:
            'Translation failed (${e.code.name}): $detail ($imageUrl)',
      );
      final errorStatus = ImageTranslationError(
        code: e.code,
        message: e.message,
      );
      _setStatus(imageUrl, errorStatus);
      return errorStatus;
    } catch (e) {
      logger?.error(
        logService,
        'Translation failed (${e.runtimeType}): $e',
        sensitiveMessage:
            'Translation failed (${e.runtimeType}): $e ($imageUrl)',
      );
      final errorStatus = ImageTranslationError(
        code: ImageTranslationErrorCode.unknown,
        message: e.toString(),
      );
      _setStatus(imageUrl, errorStatus);
      return errorStatus;
    }
  }

  void toggleVisibility(String imageUrl) {
    final current = state[imageUrl];
    if (current is ImageTranslationReady) {
      _setStatus(imageUrl, current.copyWith(visible: !current.visible));
    }
  }

  void setVisibility(String imageUrl, bool visible) {
    final current = state[imageUrl];
    if (current is ImageTranslationReady && current.visible != visible) {
      _setStatus(imageUrl, current.copyWith(visible: visible));
    }
  }

  void clear(String imageUrl) {
    if (!state.containsKey(imageUrl)) return;
    final next = {...state}..remove(imageUrl);
    state = next;
  }

  void clearAll() {
    if (state.isEmpty) return;
    state = {};
  }

  void _setStatus(String imageUrl, ImageTranslationStatus status) {
    final next = {...state}..remove(imageUrl);
    while (next.length >= _maxCachedEntries) {
      next.remove(next.keys.first);
    }
    next[imageUrl] = status;
    state = next;
  }
}

final imageTranslationProvider =
    NotifierProvider<
      ImageTranslationNotifier,
      Map<String, ImageTranslationStatus>
    >(ImageTranslationNotifier.new);

final imageTranslationForUrlProvider = Provider.autoDispose
    .family<ImageTranslationStatus, String>((ref, imageUrl) {
      final all = ref.watch(imageTranslationProvider);
      return all[imageUrl] ?? const ImageTranslationIdle();
    });

final imageTranslationAspectRatioProvider = Provider.autoDispose
    .family<double?, String>((ref, imageUrl) {
      final status = ref.watch(imageTranslationForUrlProvider(imageUrl));
      return switch (status) {
        ImageTranslationReady(:final result, visible: true) =>
          result.aspectRatio,
        _ => null,
      };
    });
