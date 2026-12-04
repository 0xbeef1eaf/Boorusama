// Package imports:
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../settings/providers.dart';
import '../../../widgets/settings_selector.dart';
import '../providers/image_translation_providers.dart';
import '../types/image_translation_settings.dart';
import '../types/language_utils.dart';
import 'image_translation_l10n.dart';
import 'image_translation_sheet.dart';

class ImageTranslationSettingsSection extends ConsumerWidget {
  const ImageTranslationSettingsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(settingsProvider);
    final translationSettings = settings.imageTranslation;
    final notifier = ref.watch(settingsNotifierProvider.notifier);
    final capabilitiesAsync = ref.watch(
      onDeviceTranslationCapabilitiesProvider,
    );
    final effectiveLanguage = ref.watch(
      effectiveImageTranslationLanguageProvider,
    );
    final supportedLanguages = ref.watch(supportedLanguagesProvider);
    final effectiveLanguageName = languageDisplayName(
      effectiveLanguage,
      supportedLanguages: supportedLanguages,
    );

    void updateTranslationSettings(ImageTranslationSettings updated) {
      notifier.updateSettings(
        settings.copyWith(imageTranslation: updated),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Divider(thickness: 1),
        KurumiSettingsHeader(
          label: context.t.image_translation.settings.title,
        ),
        ListTile(
          title: Text(context.t.image_translation.settings.status),
          onTap: () => ref
              .read(onDeviceTranslationCapabilitiesProvider.notifier)
              .refreshCapabilities(),
          subtitle: Text(
            capabilitiesAsync.when(
              data: (caps) {
                final statusText = imageTranslationCapabilitiesStatusText(
                  context,
                  caps,
                );
                if (!caps.isPrimaryReady &&
                    caps.unsupportedReason != null &&
                    caps.unsupportedReason!.trim().isNotEmpty) {
                  return '$statusText\n${caps.unsupportedReason!.trim()}';
                }
                return statusText;
              },
              loading: () => context.t.settings.data_and_storage.loading,
              error: (_, _) =>
                  context.t.image_translation.settings.status_unsupported,
            ),
          ),
          trailing: capabilitiesAsync.maybeWhen(
            data: (caps) {
              if (caps.isPrimaryDownloading) {
                return const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                );
              }
              if (caps.isPrimaryDownloadable) {
                return TextButton(
                  onPressed: () async {
                    try {
                      final updated = await ref
                          .read(
                            onDeviceTranslationCapabilitiesProvider.notifier,
                          )
                          .prepareModel(engine: caps.primaryEngine);
                      if (!context.mounted) return;
                      if (updated.isPrimaryReady) {
                        Kurumi.showSuccessToast(
                          context,
                          context
                              .t
                              .image_translation
                              .settings
                              .download_complete,
                        );
                      } else {
                        Kurumi.showErrorToast(
                          context,
                          context.t.image_translation.settings.download_failed,
                        );
                      }
                    } catch (_) {
                      if (!context.mounted) return;
                      Kurumi.showErrorToast(
                        context,
                        context.t.image_translation.settings.download_failed,
                      );
                    }
                  },
                  child: Text(
                    context.t.image_translation.settings.download_model,
                  ),
                );
              }
              return null;
            },
            orElse: () => null,
          ),
        ),
        KurumiSwitchListTile(
          title: Text(context.t.image_translation.settings.enable),
          subtitle: Text(
            context.t.image_translation.settings.enable_description,
          ),
          value: translationSettings.enabled,
          onChanged: (value) => updateTranslationSettings(
            translationSettings.copyWith(enabled: value),
          ),
        ),
        KurumiGrayedOut(
          grayedOut: !translationSettings.enabled,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SettingsNavigationTile<String>(
                title: context.t.image_translation.settings.target_language,
                value: translationSettings.targetLanguage ?? '',
                valueBuilder: (_) => translationSettings.targetLanguage == null
                    ? context.t.image_translation.settings.follow_app_language(
                        language: effectiveLanguageName,
                      )
                    : effectiveLanguageName,
                onTap: () async {
                  final selection =
                      await showImageTranslationTargetLanguagePicker(
                        context,
                        appLanguage: settings.language,
                        supportedLanguages: supportedLanguages,
                      );
                  if (selection == null) return;
                  updateTranslationSettings(
                    translationSettings.copyWith(
                      targetLanguage: () => selection.tag,
                    ),
                  );
                },
              ),
              KurumiSwitchListTile(
                title: Text(
                  context.t.image_translation.settings.auto_translate,
                ),
                subtitle: Text(
                  context
                      .t
                      .image_translation
                      .settings
                      .auto_translate_description,
                ),
                value: translationSettings.autoTranslate,
                onChanged: (value) => updateTranslationSettings(
                  translationSettings.copyWith(autoTranslate: value),
                ),
              ),
              KurumiSettingsTile<ImageTranslationOverlayStyle>(
                title: Text(context.t.image_translation.overlay_style.title),
                selectedOption: translationSettings.overlayStyle,
                items: ImageTranslationOverlayStyle.values,
                onChanged: (value) => updateTranslationSettings(
                  translationSettings.copyWith(overlayStyle: value),
                ),
                optionBuilder: (value) => Text(
                  imageTranslationOverlayStyleLabel(context, value),
                ),
                subtitle: Text(
                  imageTranslationOverlayStyleDescription(
                    context,
                    translationSettings.overlayStyle,
                  ),
                ),
              ),
              KurumiSettingsTile<OnDeviceTranslationEnginePreference>(
                title: Text(
                  context.t.image_translation.settings.preferred_engine,
                ),
                selectedOption: translationSettings.preferredEngine,
                items: OnDeviceTranslationEnginePreference.values,
                onChanged: (value) => updateTranslationSettings(
                  translationSettings.copyWith(preferredEngine: value),
                ),
                optionBuilder: (value) => Text(
                  imageTranslationEnginePreferenceLabel(context, value),
                ),
                subtitle: Text(
                  imageTranslationEnginePreferenceDescription(
                    context,
                    translationSettings.preferredEngine,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
