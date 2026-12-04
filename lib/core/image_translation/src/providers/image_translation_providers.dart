// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';

// Project imports:
import '../../../../foundation/loggers.dart';
import '../../../settings/providers.dart';
import '../data/image_translation_channel.dart';
import '../types/image_translation_result.dart';
import '../types/image_translation_settings.dart';
import '../types/language_utils.dart';

const _logService = 'ImageTranslation';

Logger? tryReadImageTranslationLogger(Ref ref) {
  try {
    return ref.read(loggerProvider);
  } catch (_) {
    return null;
  }
}

final onDeviceImageTranslationServiceProvider =
    Provider<OnDeviceImageTranslationService>(
      (ref) => const MethodChannelImageTranslationService(),
    );

class OnDeviceTranslationCapabilitiesNotifier
    extends AsyncNotifier<OnDeviceTranslationCapabilities> {
  @override
  Future<OnDeviceTranslationCapabilities> build() async {
    final service = ref.watch(onDeviceImageTranslationServiceProvider);
    final caps = await service.getCapabilities();
    _logCapabilities('Capabilities loaded', caps);
    return caps;
  }

  Future<void> refreshCapabilities() async {
    final service = ref.read(onDeviceImageTranslationServiceProvider);
    state = const AsyncLoading();
    state = await AsyncValue.guard(() async {
      final caps = await service.getCapabilities();
      _logCapabilities('Capabilities refreshed', caps);
      return caps;
    });
  }

  Future<OnDeviceTranslationCapabilities> prepareModel({
    OnDeviceTranslationEngine? engine,
  }) async {
    final service = ref.read(onDeviceImageTranslationServiceProvider);
    final current = state.valueOrNull;
    if (current != null) {
      state = AsyncData(
        OnDeviceTranslationCapabilities(
          isSupported: current.isSupported,
          primaryEngine: current.primaryEngine,
          primaryModelStatus: OnDeviceModelStatus.downloading,
          fallbackEngine: current.fallbackEngine,
          fallbackAvailable: current.fallbackAvailable,
          unsupportedReason: current.unsupportedReason,
        ),
      );
    }

    try {
      final updated = await service.prepareModel(engine: engine);
      _logCapabilities(
        'Model prepared (${engine?.name ?? 'default'})',
        updated,
      );
      state = AsyncData(updated);
      return updated;
    } catch (e) {
      tryReadImageTranslationLogger(ref)?.warn(
        _logService,
        'prepareModel failed (${e.runtimeType}): $e',
      );
      await refreshCapabilities();
      rethrow;
    }
  }

  void _logCapabilities(
    String prefix,
    OnDeviceTranslationCapabilities caps,
  ) {
    tryReadImageTranslationLogger(ref)?.info(
      _logService,
      '$prefix: supported=${caps.isSupported}, '
      'primary=${caps.primaryEngine?.name ?? 'none'}(${caps.primaryModelStatus.name}), '
      'fallback=${caps.fallbackEngine?.name ?? 'none'}(${caps.fallbackAvailable}), '
      'reason=${caps.unsupportedReason ?? 'none'}',
    );
  }
}

final onDeviceTranslationCapabilitiesProvider =
    AsyncNotifierProvider<
      OnDeviceTranslationCapabilitiesNotifier,
      OnDeviceTranslationCapabilities
    >(OnDeviceTranslationCapabilitiesNotifier.new);

final imageTranslationSettingsProvider = Provider<ImageTranslationSettings>(
  (ref) => ref.watch(settingsProvider.select((s) => s.imageTranslation)),
);

final effectiveImageTranslationLanguageProvider = Provider<String>((ref) {
  final targetOverride = ref.watch(
    imageTranslationSettingsProvider.select((s) => s.targetLanguage),
  );
  final appLanguage = ref.watch(settingsProvider.select((s) => s.language));
  final supportedLanguages = ref.watch(supportedLanguagesProvider);

  return resolveEffectiveTargetLanguage(
    overrideLanguage: targetOverride,
    appLanguage: appLanguage,
    supportedLanguages: supportedLanguages,
  );
});

final isImageTranslationAvailableProvider = Provider<bool>((ref) {
  final enabled = ref.watch(
    imageTranslationSettingsProvider.select((s) => s.enabled),
  );
  if (!enabled) return false;

  final capabilities = ref
      .watch(onDeviceTranslationCapabilitiesProvider)
      .valueOrNull;
  return capabilities?.canTranslate ?? false;
});
