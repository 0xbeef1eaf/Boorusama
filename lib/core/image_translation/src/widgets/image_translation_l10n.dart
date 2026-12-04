// Package imports:
import 'package:i18n/i18n.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../foundation/platform.dart';
import '../data/image_translation_channel.dart';
import '../providers/image_translation_controller.dart';
import '../types/image_translation_result.dart';
import '../types/image_translation_settings.dart';

String imageTranslationErrorMessage(
  BuildContext context,
  ImageTranslationError error,
) {
  final t = context.t.image_translation;
  return switch (error.code) {
    ImageTranslationErrorCode.unsupported => t.unsupported_device,
    ImageTranslationErrorCode.modelNotDownloaded =>
      isApple() ? t.apple_translation_hint : t.model_not_ready,
    ImageTranslationErrorCode.modelDownloadFailed => t.settings.download_failed,
    ImageTranslationErrorCode.imageUnavailable => t.image_unavailable,
    ImageTranslationErrorCode.imageDecodeFailed ||
    ImageTranslationErrorCode.translationFailed ||
    ImageTranslationErrorCode.invalidArguments ||
    ImageTranslationErrorCode.unknown => t.translation_failed,
  };
}

String imageTranslationEngineName(
  BuildContext context,
  OnDeviceTranslationEngine? engine,
) {
  final t = context.t.image_translation.engine;
  return switch (engine) {
    OnDeviceTranslationEngine.geminiNano => t.gemini_nano,
    OnDeviceTranslationEngine.mlKitTranslate => t.ml_kit,
    OnDeviceTranslationEngine.appleIntelligence => t.apple_intelligence,
    OnDeviceTranslationEngine.appleTranslation => t.apple_translation,
    OnDeviceTranslationEngine.unknown || null => t.offline_translator,
  };
}

String imageTranslationOverlayStyleLabel(
  BuildContext context,
  ImageTranslationOverlayStyle style,
) {
  final t = context.t.image_translation.overlay_style;
  return switch (style) {
    ImageTranslationOverlayStyle.inline => t.inline,
    ImageTranslationOverlayStyle.box => t.box,
  };
}

String imageTranslationOverlayStyleDescription(
  BuildContext context,
  ImageTranslationOverlayStyle style,
) {
  final t = context.t.image_translation.overlay_style;
  return switch (style) {
    ImageTranslationOverlayStyle.inline => t.inline_description,
    ImageTranslationOverlayStyle.box => t.box_description,
  };
}

String imageTranslationEnginePreferenceLabel(
  BuildContext context,
  OnDeviceTranslationEnginePreference preference,
) {
  final t = context.t.image_translation.engine;
  return switch (preference) {
    OnDeviceTranslationEnginePreference.auto => t.auto,
    OnDeviceTranslationEnginePreference.llmOnly => t.llm_only,
    OnDeviceTranslationEnginePreference.offlineTranslator =>
      t.offline_translator,
  };
}

String imageTranslationEnginePreferenceDescription(
  BuildContext context,
  OnDeviceTranslationEnginePreference preference,
) {
  final t = context.t.image_translation.engine;
  return switch (preference) {
    OnDeviceTranslationEnginePreference.auto => t.auto_description,
    OnDeviceTranslationEnginePreference.llmOnly => t.llm_only_description,
    OnDeviceTranslationEnginePreference.offlineTranslator =>
      t.offline_translator_description,
  };
}

String imageTranslationCapabilitiesStatusText(
  BuildContext context,
  OnDeviceTranslationCapabilities capabilities,
) {
  final t = context.t.image_translation.settings;

  if (!capabilities.canTranslate) {
    return t.status_unsupported;
  }

  if (capabilities.isPrimaryReady) {
    return t.status_ready(
      engine: imageTranslationEngineName(context, capabilities.primaryEngine),
    );
  }

  if (capabilities.isPrimaryDownloading) {
    return t.status_downloading;
  }

  if (capabilities.isPrimaryDownloadable) {
    return t.status_downloadable(
      engine: imageTranslationEngineName(context, capabilities.primaryEngine),
    );
  }

  return t.status_fallback(
    engine: imageTranslationEngineName(context, capabilities.fallbackEngine),
  );
}
