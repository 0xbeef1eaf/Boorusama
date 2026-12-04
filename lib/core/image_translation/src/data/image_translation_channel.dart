// Flutter imports:
import 'package:flutter/services.dart';

// Project imports:
import '../types/image_translation_result.dart';
import '../types/image_translation_settings.dart';

enum ImageTranslationErrorCode {
  unsupported,
  modelNotDownloaded,
  modelDownloadFailed,
  imageDecodeFailed,
  imageUnavailable,
  translationFailed,
  invalidArguments,
  unknown,
}

class ImageTranslationException implements Exception {
  const ImageTranslationException(this.code, [this.message]);

  final ImageTranslationErrorCode code;
  final String? message;

  @override
  String toString() => 'ImageTranslationException($code, $message)';
}

abstract interface class OnDeviceImageTranslationService {
  Future<OnDeviceTranslationCapabilities> getCapabilities();

  Future<OnDeviceTranslationCapabilities> prepareModel({
    OnDeviceTranslationEngine? engine,
  });

  Future<ImageTranslationResult> translateImage({
    required String imagePath,
    required String targetLanguage,
    required String targetLanguageName,
    required OnDeviceTranslationEnginePreference preferredEngine,
  });
}

class MethodChannelImageTranslationService
    implements OnDeviceImageTranslationService {
  const MethodChannelImageTranslationService({
    MethodChannel channel = const MethodChannel('image_translation'),
  }) : _channel = channel;

  final MethodChannel _channel;

  @override
  Future<OnDeviceTranslationCapabilities> getCapabilities() async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'getCapabilities',
      );
      return OnDeviceTranslationCapabilities.fromMap(result);
    } on MissingPluginException {
      return OnDeviceTranslationCapabilities.unsupported;
    } on PlatformException {
      return OnDeviceTranslationCapabilities.unsupported;
    }
  }

  @override
  Future<OnDeviceTranslationCapabilities> prepareModel({
    OnDeviceTranslationEngine? engine,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'prepareModel',
        engine != null ? {'engine': engine.wireName} : null,
      );
      return OnDeviceTranslationCapabilities.fromMap(result);
    } on MissingPluginException {
      return OnDeviceTranslationCapabilities.unsupported;
    } on PlatformException catch (e) {
      throw ImageTranslationException(
        _mapPlatformCode(e.code),
        e.message,
      );
    }
  }

  @override
  Future<ImageTranslationResult> translateImage({
    required String imagePath,
    required String targetLanguage,
    required String targetLanguageName,
    required OnDeviceTranslationEnginePreference preferredEngine,
  }) async {
    try {
      final result = await _channel.invokeMapMethod<Object?, Object?>(
        'translateImage',
        {
          'imagePath': imagePath,
          'targetLanguage': targetLanguage,
          'targetLanguageName': targetLanguageName,
          'preferredEngine': preferredEngine.name,
        },
      );

      if (result == null) {
        throw const ImageTranslationException(
          ImageTranslationErrorCode.translationFailed,
        );
      }

      return ImageTranslationResult.fromMap(
        result,
        fallbackTargetLanguage: targetLanguage,
      );
    } on MissingPluginException {
      throw const ImageTranslationException(
        ImageTranslationErrorCode.unsupported,
      );
    } on PlatformException catch (e) {
      throw ImageTranslationException(
        _mapPlatformCode(e.code),
        e.message,
      );
    }
  }

  ImageTranslationErrorCode _mapPlatformCode(String code) => switch (code) {
    'UNSUPPORTED' => ImageTranslationErrorCode.unsupported,
    'MODEL_NOT_DOWNLOADED' => ImageTranslationErrorCode.modelNotDownloaded,
    'MODEL_DOWNLOAD_FAILED' => ImageTranslationErrorCode.modelDownloadFailed,
    'IMAGE_DECODE_FAILED' => ImageTranslationErrorCode.imageDecodeFailed,
    'INVALID_ARGUMENTS' => ImageTranslationErrorCode.invalidArguments,
    'TRANSLATION_FAILED' => ImageTranslationErrorCode.translationFailed,
    _ => ImageTranslationErrorCode.unknown,
  };
}
