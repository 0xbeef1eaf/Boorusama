// Package imports:
import 'package:collection/collection.dart';
import 'package:equatable/equatable.dart';
import 'package:i18n/i18n.dart';

// Project imports:
import 'image_translation_result.dart';

class TranslationLanguageOption extends Equatable {
  const TranslationLanguageOption({
    required this.tag,
    required this.name,
  });

  final String tag;
  final String name;

  @override
  List<Object?> get props => [tag, name];
}

const kImageTranslationLanguages = <TranslationLanguageOption>[
  TranslationLanguageOption(tag: 'en-US', name: 'English'),
  TranslationLanguageOption(tag: 'ja-JP', name: 'Japanese'),
  TranslationLanguageOption(tag: 'zh-CN', name: 'Chinese (Simplified)'),
  TranslationLanguageOption(tag: 'zh-TW', name: 'Chinese (Traditional)'),
  TranslationLanguageOption(tag: 'ko-KR', name: 'Korean'),
  TranslationLanguageOption(tag: 'es-ES', name: 'Spanish'),
  TranslationLanguageOption(tag: 'fr-FR', name: 'French'),
  TranslationLanguageOption(tag: 'de-DE', name: 'German'),
  TranslationLanguageOption(tag: 'it-IT', name: 'Italian'),
  TranslationLanguageOption(tag: 'pt-BR', name: 'Portuguese (Brazil)'),
  TranslationLanguageOption(tag: 'pt-PT', name: 'Portuguese (Portugal)'),
  TranslationLanguageOption(tag: 'ru-RU', name: 'Russian'),
  TranslationLanguageOption(tag: 'uk-UA', name: 'Ukrainian'),
  TranslationLanguageOption(tag: 'ar', name: 'Arabic'),
  TranslationLanguageOption(tag: 'vi-VN', name: 'Vietnamese'),
  TranslationLanguageOption(tag: 'th-TH', name: 'Thai'),
  TranslationLanguageOption(tag: 'id-ID', name: 'Indonesian'),
  TranslationLanguageOption(tag: 'tr-TR', name: 'Turkish'),
  TranslationLanguageOption(tag: 'hi-IN', name: 'Hindi'),
  TranslationLanguageOption(tag: 'pl-PL', name: 'Polish'),
  TranslationLanguageOption(tag: 'nl-NL', name: 'Dutch'),
  TranslationLanguageOption(tag: 'ro-RO', name: 'Romanian'),
  TranslationLanguageOption(tag: 'nb-NO', name: 'Norwegian Bokmål'),
  TranslationLanguageOption(tag: 'be-BY', name: 'Belarusian'),
  TranslationLanguageOption(tag: 'ta-IN', name: 'Tamil'),
];

String normalizeLanguageTag(String? raw) {
  final trimmed = raw?.trim().replaceAll('_', '-') ?? '';
  if (trimmed.isEmpty) return 'en-US';
  if (trimmed.toLowerCase() == 'ar-aa') return 'ar';

  return trimmed;
}

String primaryLanguageSubtag(String tag) {
  final normalized = normalizeLanguageTag(tag).toLowerCase();
  final separator = normalized.indexOf('-');
  return separator == -1 ? normalized : normalized.substring(0, separator);
}

String resolveEffectiveTargetLanguage({
  required String? overrideLanguage,
  required String appLanguage,
  List<BooruLanguage>? supportedLanguages,
}) {
  final raw = switch (overrideLanguage) {
    final String s when s.trim().isNotEmpty => s,
    _ => switch (supportedLanguages) {
      final langs? =>
        findLanguageByNameOrLocale(langs, appLanguage)?.locale ?? appLanguage,
      null => appLanguage,
    },
  };

  return normalizeLanguageTag(raw);
}

String languageDisplayName(
  String tag, {
  List<BooruLanguage>? supportedLanguages,
}) {
  final normalized = normalizeLanguageTag(tag);

  final exactMatch = kImageTranslationLanguages.firstWhereOrNull(
    (option) => option.tag.toLowerCase() == normalized.toLowerCase(),
  );
  if (exactMatch != null) return exactMatch.name;

  final booruMatch = switch (supportedLanguages) {
    final langs? => findLanguageByNameOrLocale(langs, normalized),
    null => null,
  };
  if (booruMatch != null) return booruMatch.name;

  final primary = primaryLanguageSubtag(normalized);
  final primaryMatch = kImageTranslationLanguages.firstWhereOrNull(
    (option) => primaryLanguageSubtag(option.tag) == primary,
  );
  if (primaryMatch != null) return primaryMatch.name;

  return normalized;
}

bool isSameLanguage(String? sourceTag, String targetTag) {
  final source = sourceTag?.trim() ?? '';
  if (source.isEmpty || source.toLowerCase() == 'und') return false;

  final normalizedSource = normalizeLanguageTag(source).toLowerCase();
  final normalizedTarget = normalizeLanguageTag(targetTag).toLowerCase();

  final sourcePrimary = primaryLanguageSubtag(normalizedSource);
  final targetPrimary = primaryLanguageSubtag(normalizedTarget);
  if (sourcePrimary != targetPrimary) return false;

  if (sourcePrimary == 'zh') {
    final sourceParts = normalizedSource.split('-');
    final targetParts = normalizedTarget.split('-');
    if (sourceParts.length > 1 && targetParts.length > 1) {
      final sourceTraditional = _isTraditionalChineseTag(normalizedSource);
      final targetTraditional = _isTraditionalChineseTag(normalizedTarget);
      if (sourceTraditional != null && targetTraditional != null) {
        return sourceTraditional == targetTraditional;
      }
    }
  }

  return true;
}

bool? _isTraditionalChineseTag(String tag) {
  final lower = tag.toLowerCase();
  if (lower.contains('hant') ||
      lower.endsWith('-tw') ||
      lower.endsWith('-hk') ||
      lower.endsWith('-mo')) {
    return true;
  }
  if (lower.contains('hans') ||
      lower.endsWith('-cn') ||
      lower.endsWith('-sg')) {
    return false;
  }
  return null;
}

List<TranslatedTextBlock> filterDisplayableBlocks(
  List<TranslatedTextBlock> blocks,
  String targetLanguage,
) {
  return [
    for (final block in blocks)
      if (block.translatedText.trim().isNotEmpty &&
          !(isSameLanguage(block.sourceLanguage, targetLanguage) &&
              _normalizeForComparison(block.translatedText) ==
                  _normalizeForComparison(block.originalText)))
        block,
  ];
}

String _normalizeForComparison(String value) =>
    value.trim().replaceAll(RegExp(r'\s+'), ' ').toLowerCase();
