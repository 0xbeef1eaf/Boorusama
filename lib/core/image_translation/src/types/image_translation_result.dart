// Package imports:
import 'package:equatable/equatable.dart';

enum OnDeviceTranslationEngine {
  geminiNano,
  mlKitTranslate,
  appleIntelligence,
  appleTranslation,
  unknown;

  factory OnDeviceTranslationEngine.parse(String? value) => switch (value) {
    'geminiNano' => geminiNano,
    'mlKitTranslate' => mlKitTranslate,
    'appleIntelligence' => appleIntelligence,
    'appleTranslation' => appleTranslation,
    _ => unknown,
  };

  String get wireName => name;
}

enum OnDeviceModelStatus {
  available,
  downloadable,
  downloading,
  unavailable;

  factory OnDeviceModelStatus.parse(String? value) => switch (value) {
    'available' => available,
    'downloadable' => downloadable,
    'downloading' => downloading,
    _ => unavailable,
  };
}

class OnDeviceTranslationCapabilities extends Equatable {
  const OnDeviceTranslationCapabilities({
    required this.isSupported,
    required this.primaryModelStatus,
    required this.fallbackAvailable,
    this.primaryEngine,
    this.fallbackEngine,
    this.unsupportedReason,
  });

  factory OnDeviceTranslationCapabilities.fromMap(Map<Object?, Object?>? map) {
    if (map == null) return unsupported;

    final isSupported = switch (map['isSupported']) {
      final bool v => v,
      _ => false,
    };

    final primaryEngine = switch (map['primaryEngine']) {
      final String s when s.isNotEmpty => OnDeviceTranslationEngine.parse(s),
      _ => null,
    };

    final primaryModelStatus = switch (map['primaryModelStatus']) {
      final String s => OnDeviceModelStatus.parse(s),
      _ => OnDeviceModelStatus.unavailable,
    };

    final fallbackEngine = switch (map['fallbackEngine']) {
      final String s when s.isNotEmpty => OnDeviceTranslationEngine.parse(s),
      _ => null,
    };

    final fallbackAvailable = switch (map['fallbackAvailable']) {
      final bool v => v,
      _ => false,
    };

    final unsupportedReason = switch (map['unsupportedReason']) {
      final String s when s.isNotEmpty => s,
      _ => null,
    };

    return OnDeviceTranslationCapabilities(
      isSupported: isSupported,
      primaryEngine: primaryEngine,
      primaryModelStatus: primaryModelStatus,
      fallbackEngine: fallbackEngine,
      fallbackAvailable: fallbackAvailable,
      unsupportedReason: unsupportedReason,
    );
  }

  static const unsupported = OnDeviceTranslationCapabilities(
    isSupported: false,
    primaryModelStatus: OnDeviceModelStatus.unavailable,
    fallbackAvailable: false,
  );

  final bool isSupported;
  final OnDeviceTranslationEngine? primaryEngine;
  final OnDeviceModelStatus primaryModelStatus;
  final OnDeviceTranslationEngine? fallbackEngine;
  final bool fallbackAvailable;
  final String? unsupportedReason;

  bool get canTranslate =>
      isSupported &&
      (primaryModelStatus == OnDeviceModelStatus.available ||
          primaryModelStatus == OnDeviceModelStatus.downloadable ||
          fallbackAvailable);

  bool get isPrimaryReady =>
      primaryModelStatus == OnDeviceModelStatus.available;

  bool get isPrimaryDownloadable =>
      primaryModelStatus == OnDeviceModelStatus.downloadable;

  bool get isPrimaryDownloading =>
      primaryModelStatus == OnDeviceModelStatus.downloading;

  @override
  List<Object?> get props => [
    isSupported,
    primaryEngine,
    primaryModelStatus,
    fallbackEngine,
    fallbackAvailable,
    unsupportedReason,
  ];
}

class TranslatedTextBlock extends Equatable {
  const TranslatedTextBlock({
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    required this.originalText,
    required this.translatedText,
    this.sourceLanguage,
    this.isVertical = false,
  });

  final double left;
  final double top;
  final double width;
  final double height;
  final String originalText;
  final String translatedText;
  final String? sourceLanguage;
  final bool isVertical;

  static TranslatedTextBlock? tryFromMap(Map<Object?, Object?>? map) {
    if (map == null) return null;

    final rawLeft = switch (map['left']) {
      final num n when n.isFinite => n.toDouble(),
      _ => null,
    };
    final rawTop = switch (map['top']) {
      final num n when n.isFinite => n.toDouble(),
      _ => null,
    };
    final rawWidth = switch (map['width']) {
      final num n when n.isFinite => n.toDouble(),
      _ => null,
    };
    final rawHeight = switch (map['height']) {
      final num n when n.isFinite => n.toDouble(),
      _ => null,
    };

    if (rawLeft == null ||
        rawTop == null ||
        rawWidth == null ||
        rawHeight == null ||
        rawWidth <= 0 ||
        rawHeight <= 0) {
      return null;
    }

    final left = rawLeft.clamp(0.0, 1.0);
    final top = rawTop.clamp(0.0, 1.0);
    final width = rawWidth.clamp(0.0, 1.0 - left);
    final height = rawHeight.clamp(0.0, 1.0 - top);

    if (width <= 0 || height <= 0) {
      return null;
    }

    final originalText = switch (map['originalText']) {
      final String s => s.trim(),
      _ => '',
    };
    final translatedText = switch (map['translatedText']) {
      final String s => s.trim(),
      _ => '',
    };

    if (originalText.isEmpty || translatedText.isEmpty) {
      return null;
    }

    final sourceLanguage = switch (map['sourceLanguage']) {
      final String s when s.trim().isNotEmpty => s.trim(),
      _ => null,
    };

    final isVertical = switch (map['isVertical']) {
      final bool v => v,
      _ => false,
    };

    return TranslatedTextBlock(
      left: left,
      top: top,
      width: width,
      height: height,
      originalText: originalText,
      translatedText: translatedText,
      sourceLanguage: sourceLanguage,
      isVertical: isVertical,
    );
  }

  @override
  List<Object?> get props => [
    left,
    top,
    width,
    height,
    originalText,
    translatedText,
    sourceLanguage,
    isVertical,
  ];
}

class ImageTranslationResult extends Equatable {
  const ImageTranslationResult({
    required this.blocks,
    required this.engine,
    required this.targetLanguage,
    required this.imageWidth,
    required this.imageHeight,
  });

  factory ImageTranslationResult.fromMap(
    Map<Object?, Object?> map, {
    required String fallbackTargetLanguage,
  }) {
    final rawBlocks = switch (map['blocks']) {
      final List<Object?> list => list,
      _ => const <Object?>[],
    };

    final blocks = [
      for (final item in rawBlocks)
        if (item is Map<Object?, Object?>)
          ?TranslatedTextBlock.tryFromMap(item),
    ];

    final engine = switch (map['engine']) {
      final String s => OnDeviceTranslationEngine.parse(s),
      _ => OnDeviceTranslationEngine.unknown,
    };

    final targetLanguage = switch (map['targetLanguage']) {
      final String s when s.trim().isNotEmpty => s.trim(),
      _ => fallbackTargetLanguage,
    };

    final imageWidth = switch (map['imageWidth']) {
      final num n when n.isFinite && n > 0 => n.toDouble(),
      _ => 0.0,
    };
    final imageHeight = switch (map['imageHeight']) {
      final num n when n.isFinite && n > 0 => n.toDouble(),
      _ => 0.0,
    };

    return ImageTranslationResult(
      blocks: blocks,
      engine: engine,
      targetLanguage: targetLanguage,
      imageWidth: imageWidth,
      imageHeight: imageHeight,
    );
  }

  final List<TranslatedTextBlock> blocks;
  final OnDeviceTranslationEngine engine;
  final String targetLanguage;
  final double imageWidth;
  final double imageHeight;

  double? get aspectRatio =>
      imageWidth > 0 && imageHeight > 0 ? imageWidth / imageHeight : null;

  ImageTranslationResult copyWith({
    List<TranslatedTextBlock>? blocks,
    OnDeviceTranslationEngine? engine,
    String? targetLanguage,
    double? imageWidth,
    double? imageHeight,
  }) => ImageTranslationResult(
    blocks: blocks ?? this.blocks,
    engine: engine ?? this.engine,
    targetLanguage: targetLanguage ?? this.targetLanguage,
    imageWidth: imageWidth ?? this.imageWidth,
    imageHeight: imageHeight ?? this.imageHeight,
  );

  @override
  List<Object?> get props => [
    blocks,
    engine,
    targetLanguage,
    imageWidth,
    imageHeight,
  ];
}
