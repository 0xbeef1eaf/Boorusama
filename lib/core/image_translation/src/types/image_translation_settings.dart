// Package imports:
import 'package:equatable/equatable.dart';

enum ImageTranslationOverlayStyle {
  inline,
  box;

  factory ImageTranslationOverlayStyle.parse(dynamic value) => switch (value) {
    'inline' || '0' || 0 => inline,
    'box' || '1' || 1 => box,
    _ => defaultValue,
  };

  static const ImageTranslationOverlayStyle defaultValue = inline;

  dynamic toData() => name;
}

enum OnDeviceTranslationEnginePreference {
  auto,
  llmOnly,
  offlineTranslator;

  factory OnDeviceTranslationEnginePreference.parse(dynamic value) =>
      switch (value) {
        'auto' || '0' || 0 => auto,
        'llmOnly' || 'llm_only' || '1' || 1 => llmOnly,
        'offlineTranslator' ||
        'offline_translator' ||
        '2' ||
        2 => offlineTranslator,
        _ => defaultValue,
      };

  static const OnDeviceTranslationEnginePreference defaultValue = auto;

  dynamic toData() => name;
}

class ImageTranslationSettings extends Equatable {
  const ImageTranslationSettings({
    this.enabled = true,
    this.targetLanguage,
    this.autoTranslate = false,
    this.overlayStyle = ImageTranslationOverlayStyle.defaultValue,
    this.preferredEngine = OnDeviceTranslationEnginePreference.defaultValue,
  });

  factory ImageTranslationSettings.parse(dynamic value) => switch (value) {
    final Map<Object?, Object?> json => ImageTranslationSettings(
      enabled: switch (json['enabled']) {
        final bool v => v,
        _ => true,
      },
      targetLanguage: switch (json['targetLanguage']) {
        final String s when s.trim().isNotEmpty => s.trim(),
        _ => null,
      },
      autoTranslate: switch (json['autoTranslate']) {
        final bool v => v,
        _ => false,
      },
      overlayStyle: ImageTranslationOverlayStyle.parse(json['overlayStyle']),
      preferredEngine: OnDeviceTranslationEnginePreference.parse(
        json['preferredEngine'],
      ),
    ),
    _ => defaultValue,
  };

  static const defaultValue = ImageTranslationSettings();

  final bool enabled;
  final String? targetLanguage;
  final bool autoTranslate;
  final ImageTranslationOverlayStyle overlayStyle;
  final OnDeviceTranslationEnginePreference preferredEngine;

  ImageTranslationSettings copyWith({
    bool? enabled,
    String? Function()? targetLanguage,
    bool? autoTranslate,
    ImageTranslationOverlayStyle? overlayStyle,
    OnDeviceTranslationEnginePreference? preferredEngine,
  }) => ImageTranslationSettings(
    enabled: enabled ?? this.enabled,
    targetLanguage: targetLanguage != null
        ? targetLanguage()
        : this.targetLanguage,
    autoTranslate: autoTranslate ?? this.autoTranslate,
    overlayStyle: overlayStyle ?? this.overlayStyle,
    preferredEngine: preferredEngine ?? this.preferredEngine,
  );

  Map<String, dynamic> toJson() => {
    'enabled': enabled,
    'targetLanguage': ?targetLanguage,
    'autoTranslate': autoTranslate,
    'overlayStyle': overlayStyle.toData(),
    'preferredEngine': preferredEngine.toData(),
  };

  @override
  List<Object?> get props => [
    enabled,
    targetLanguage,
    autoTranslate,
    overlayStyle,
    preferredEngine,
  ];
}
