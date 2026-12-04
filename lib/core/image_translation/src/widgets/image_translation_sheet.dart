// Package imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';

// Project imports:
import '../../../../foundation/clipboard.dart';
import '../../../configs/config/types.dart';
import '../../../router.dart';
import '../../../settings/providers.dart';
import '../../../widgets/option_searchable_sheet.dart';
import '../providers/image_translation_controller.dart';
import '../providers/image_translation_providers.dart';
import '../types/language_utils.dart';
import 'image_translation_l10n.dart';

Future<({String? tag})?> showImageTranslationTargetLanguagePicker(
  BuildContext context, {
  required String appLanguage,
  required List<BooruLanguage> supportedLanguages,
}) async {
  final appLanguageName = languageDisplayName(
    resolveEffectiveTargetLanguage(
      overrideLanguage: null,
      appLanguage: appLanguage,
      supportedLanguages: supportedLanguages,
    ),
    supportedLanguages: supportedLanguages,
  );

  final options = [
    _LanguageChoice(
      tag: null,
      label: context.t.image_translation.settings.follow_app_language(
        language: appLanguageName,
      ),
    ),
    for (final lang in kImageTranslationLanguages)
      _LanguageChoice(tag: lang.tag, label: lang.name),
  ];

  final selected = await showOptionSearchableSheet<_LanguageChoice>(
    context,
    title: context.t.image_translation.settings.target_language,
    items: options,
    optionValueBuilder: (option) => option.label,
  );

  return selected != null ? (tag: selected.tag) : null;
}

Future<void> showImageTranslationSheet(
  BuildContext context, {
  required String imageUrl,
  required BooruConfigAuth config,
  ImageCacheManager? imageCacheManager,
}) {
  return Kurumi.showAdaptiveBottomSheet<void>(
    context,
    settings: const RouteSettings(name: 'image_translation'),
    backgroundColor: Colors.transparent,
    builder: (context) => ImageTranslationSheet(
      imageUrl: imageUrl,
      config: config,
      imageCacheManager: imageCacheManager,
    ),
  );
}

class ImageTranslationSheet extends ConsumerWidget {
  const ImageTranslationSheet({
    required this.imageUrl,
    required this.config,
    super.key,
    this.imageCacheManager,
  });

  final String imageUrl;
  final BooruConfigAuth config;
  final ImageCacheManager? imageCacheManager;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Kurumi.themeOf(context);
    final bottomPadding = MediaQuery.paddingOf(context).bottom;
    final status = ref.watch(imageTranslationForUrlProvider(imageUrl));
    final translationSettings = ref.watch(imageTranslationSettingsProvider);
    final effectiveLanguage = ref.watch(
      effectiveImageTranslationLanguageProvider,
    );
    final supportedLanguages = ref.watch(supportedLanguagesProvider);
    final appSettings = ref.watch(settingsProvider);
    final notifier = ref.watch(imageTranslationProvider.notifier);

    final effectiveLanguageName = languageDisplayName(
      effectiveLanguage,
      supportedLanguages: supportedLanguages,
    );
    final targetSubtitle = translationSettings.targetLanguage == null
        ? context.t.image_translation.settings.follow_app_language(
            language: effectiveLanguageName,
          )
        : effectiveLanguageName;

    final isLoading = status is ImageTranslationLoading;

    return ColoredBox(
      color: theme.colorScheme.surfaceContainerLow,
      child: Container(
        margin: EdgeInsets.only(bottom: bottomPadding, left: 4, right: 4),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: theme.colorScheme.surfaceContainerLow,
          borderRadius: const BorderRadius.vertical(
            top: Radius.circular(16),
          ),
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      context.t.image_translation.settings.title,
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  if (status case ImageTranslationReady(:final result))
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.secondaryContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        imageTranslationEngineName(context, result.engine),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Symbols.translate),
                title: Text(
                  context.t.image_translation.settings.target_language,
                ),
                subtitle: Text(targetSubtitle),
                trailing: const Icon(Symbols.chevron_right),
                onTap: () => _pickTargetLanguage(
                  context,
                  ref,
                  appLanguage: appSettings.language,
                  supportedLanguages: supportedLanguages,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  if (status case ImageTranslationReady(:final visible))
                    FilledButton.tonalIcon(
                      onPressed: () => notifier.toggleVisibility(imageUrl),
                      icon: Icon(
                        visible ? Symbols.visibility_off : Symbols.visibility,
                      ),
                      label: Text(
                        visible
                            ? context.t.image_translation.hide_translation
                            : context.t.image_translation.show_translation,
                      ),
                    ),
                  FilledButton.tonalIcon(
                    onPressed: isLoading
                        ? null
                        : () => notifier.translate(
                            imageUrl: imageUrl,
                            config: config,
                            imageCacheManager: imageCacheManager,
                            force: true,
                          ),
                    icon: const Icon(Symbols.refresh),
                    label: Text(
                      status is ImageTranslationReady ||
                              status is ImageTranslationEmpty ||
                              status is ImageTranslationError
                          ? context.t.image_translation.retranslate
                          : context.t.image_translation.translate_image,
                    ),
                  ),
                  OutlinedButton.icon(
                    onPressed: () {
                      final router = ref.router;
                      Navigator.of(context).pop();
                      router.push(
                        Uri(
                          path: '/settings',
                          queryParameters: {'initial': 'viewer'},
                        ).toString(),
                      );
                    },
                    icon: const Icon(Symbols.settings),
                    label: Text(context.t.image_translation.open_settings),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              switch (status) {
                ImageTranslationLoading(:final downloadingModel) => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const LinearProgressIndicator(),
                    const SizedBox(height: 8),
                    Text(
                      downloadingModel
                          ? context.t.image_translation.downloading_model
                          : context.t.image_translation.translating,
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                ),
                ImageTranslationEmpty() => Text(
                  context.t.image_translation.no_text_found,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                final ImageTranslationError err => Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      imageTranslationErrorMessage(context, err),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.error,
                      ),
                    ),
                    if (err.message != null &&
                        err.message!.trim().isNotEmpty) ...[
                      const SizedBox(height: 6),
                      SelectableText(
                        err.message!.trim(),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
                ImageTranslationReady(:final result) => Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      context.t.image_translation.detected_blocks,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final block in result.blocks) ...[
                      Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    block.translatedText,
                                    style: theme.textTheme.bodyMedium,
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    block.originalText,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              iconSize: 18,
                              visualDensity: VisualDensity.compact,
                              tooltip:
                                  context.t.image_translation.copy_translation,
                              icon: const Icon(Icons.content_copy),
                              onPressed: () =>
                                  AppClipboard.copyWithDefaultToast(
                                    context,
                                    block.translatedText,
                                  ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                  ],
                ),
                ImageTranslationIdle() => const SizedBox.shrink(),
              },
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _pickTargetLanguage(
    BuildContext context,
    WidgetRef ref, {
    required String appLanguage,
    required List<BooruLanguage> supportedLanguages,
  }) async {
    final selection = await showImageTranslationTargetLanguagePicker(
      context,
      appLanguage: appLanguage,
      supportedLanguages: supportedLanguages,
    );

    if (selection == null) return;

    final currentSettings = ref.read(settingsProvider);
    await ref
        .read(settingsNotifierProvider.notifier)
        .updateSettings(
          currentSettings.copyWith(
            imageTranslation: currentSettings.imageTranslation.copyWith(
              targetLanguage: () => selection.tag,
            ),
          ),
        );

    final nextEffectiveTag = resolveEffectiveTargetLanguage(
      overrideLanguage: selection.tag,
      appLanguage: appLanguage,
      supportedLanguages: supportedLanguages,
    );

    await ref
        .read(imageTranslationProvider.notifier)
        .translate(
          imageUrl: imageUrl,
          config: config,
          imageCacheManager: imageCacheManager,
          targetLanguageOverride: nextEffectiveTag,
          force: true,
        );
  }
}

class _LanguageChoice {
  const _LanguageChoice({
    required this.tag,
    required this.label,
  });

  final String? tag;
  final String label;
}
