// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';

// Project imports:
import '../../../settings/providers.dart';
import '../data/image_translation_channel.dart';
import '../types/image_translation_result.dart';
import '../types/image_translation_settings.dart';
import '../types/language_utils.dart';

final onDeviceImageTranslationServiceProvider =
    Provider<OnDeviceImageTranslationService>(
      (ref) => const MethodChannelImageTranslationService(),
    );

class OnDeviceTranslationCapabilitiesNotifier
    extends AsyncNotifier<OnDeviceTranslationCapabilities> {
  @override
  Future<OnDeviceTranslationCapabilities> build() {
    final service = ref.watch(onDeviceImageTranslationServiceProvider);
    return service.getCapabilities();
  }

  Future<void> refreshCapabilities() async {
    final service = ref.read(onDeviceImageTranslationServiceProvider);
    state = const AsyncLoading();
    state = await AsyncValue.guard(service.getCapabilities);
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
      state = AsyncData(updated);
      return updated;
    } catch (e) {
      await refreshCapabilities();
      rethrow;
    }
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
