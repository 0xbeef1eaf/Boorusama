// Dart imports:
import 'dart:math' as math;

// Flutter imports:
import 'package:flutter/painting.dart';

// Package imports:
import 'package:equatable/equatable.dart';

// Project imports:
import '../types/image_translation_result.dart';

class OverlayBlockLayout extends Equatable {
  const OverlayBlockLayout({
    required this.block,
    required this.rect,
    required this.fontSize,
  });

  final TranslatedTextBlock block;
  final Rect rect;
  final double fontSize;

  @override
  List<Object?> get props => [block, rect, fontSize];
}

Rect computeTranslationOverlayRect({
  required TranslatedTextBlock block,
  required Size containerSize,
  required String targetLanguage,
}) {
  final containerWidth = containerSize.width;
  final containerHeight = containerSize.height;

  if (containerWidth <= 0 || containerHeight <= 0) {
    return Rect.zero;
  }

  final rawLeft = block.left * containerWidth;
  final rawTop = block.top * containerHeight;
  final rawWidth = block.width * containerWidth;
  final rawHeight = block.height * containerHeight;

  const boxPadding = 2.0;
  var left = rawLeft - boxPadding;
  var top = rawTop - boxPadding;
  var width = rawWidth + boxPadding * 2;
  var height = rawHeight + boxPadding * 2;

  final isVerticalBubble = block.isVertical || rawWidth < rawHeight * 0.65;
  if (isVerticalBubble && _usesHorizontalOverlayText(targetLanguage)) {
    final targetAreaWidth = math.sqrt(rawWidth * rawHeight * 1.65);
    final minReadableWidth = block.translatedText.trim().length > 4
        ? 56.0
        : rawWidth;
    final desiredWidth = math.min(
      containerWidth * 0.42,
      math.max(width, math.max(targetAreaWidth, minReadableWidth)),
    );
    final expandedWidth = desiredWidth.clamp(0.0, containerWidth);
    final centerX = rawLeft + rawWidth / 2;
    left = centerX - expandedWidth / 2;
    width = expandedWidth;
  }

  final minWidth = math.min<double>(18, containerWidth);
  final minHeight = math.min<double>(14, containerHeight);
  width = width.clamp(minWidth, containerWidth);
  height = height.clamp(minHeight, containerHeight);

  left = left.clamp(0, math.max<double>(0, containerWidth - width));
  top = top.clamp(0, math.max<double>(0, containerHeight - height));

  return Rect.fromLTWH(left, top, width, height);
}

double computeOverlayFontSize({
  required String text,
  required Size boxSize,
  double minFontSize = 8.0,
  double maxFontSize = 24.0,
  double padding = 3.0,
}) {
  final availableWidth = boxSize.width - padding * 2;
  final availableHeight = boxSize.height - padding * 2;
  final trimmed = text.trim();

  if (availableWidth <= 0 || availableHeight <= 0 || trimmed.isEmpty) {
    return minFontSize;
  }

  var low = minFontSize;
  var high = maxFontSize;
  var bestFontSize = minFontSize;

  while (low <= high) {
    final mid = (low + high) / 2;
    final painter = TextPainter(
      text: TextSpan(
        text: trimmed,
        style: TextStyle(fontSize: mid, height: 1.15),
      ),
      textDirection: TextDirection.ltr,
    )..layout(maxWidth: availableWidth);

    if (painter.width <= availableWidth && painter.height <= availableHeight) {
      bestFontSize = mid;
      low = mid + 0.5;
    } else {
      high = mid - 0.5;
    }
  }

  return bestFontSize;
}

List<OverlayBlockLayout> computeTranslationOverlayLayouts({
  required List<TranslatedTextBlock> blocks,
  required Size containerSize,
  required String targetLanguage,
}) {
  if (blocks.isEmpty || containerSize.width <= 0 || containerSize.height <= 0) {
    return const [];
  }

  final rects = [
    for (final block in blocks)
      computeTranslationOverlayRect(
        block: block,
        containerSize: containerSize,
        targetLanguage: targetLanguage,
      ),
  ];

  // Separate slightly colliding boxes vertically while keeping them inside bounds.
  final sortedIndices = [for (var i = 0; i < rects.length; i++) i]
    ..sort((a, b) {
      final topCmp = rects[a].top.compareTo(rects[b].top);
      return topCmp != 0 ? topCmp : rects[a].left.compareTo(rects[b].left);
    });

  const minGap = 2.0;
  for (var i = 0; i < sortedIndices.length; i++) {
    final currentIdx = sortedIndices[i];

    for (var j = 0; j < i; j++) {
      final current = rects[currentIdx];
      final prev = rects[sortedIndices[j]];
      final overlapX =
          math.min(prev.right, current.right) -
          math.max(prev.left, current.left);
      final minWidth = math.min(prev.width, current.width);
      if (minWidth <= 0 || overlapX <= minWidth * 0.5) continue;

      if (current.top < prev.bottom + minGap && current.bottom > prev.top) {
        final shiftedTop = math.min(
          prev.bottom + minGap,
          math.max<double>(0, containerSize.height - current.height),
        );
        if (shiftedTop > current.top) {
          rects[currentIdx] = Rect.fromLTWH(
            current.left,
            shiftedTop,
            current.width,
            current.height,
          );
        }
      }
    }
  }

  return [
    for (var i = 0; i < blocks.length; i++)
      OverlayBlockLayout(
        block: blocks[i],
        rect: rects[i],
        fontSize: computeOverlayFontSize(
          text: blocks[i].translatedText,
          boxSize: rects[i].size,
        ),
      ),
  ];
}

bool _usesHorizontalOverlayText(String targetLanguage) =>
    targetLanguage.trim().isNotEmpty;
