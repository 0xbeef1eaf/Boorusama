// Package imports:
import 'package:anchor_ui/anchor_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../foundation/clipboard.dart';
import '../../../../foundation/platform.dart';
import '../layout/overlay_layout.dart';
import '../providers/image_translation_controller.dart';
import '../providers/image_translation_providers.dart';
import '../types/image_translation_settings.dart';

const _maxPopoverWidth = 260.0;
const _maxPopoverHeight = 280.0;

class PostImageTranslationOverlay extends ConsumerWidget {
  const PostImageTranslationOverlay({
    required this.imageUrl,
    super.key,
    this.onOverlayVisibleChanged,
    this.overlayStyleOverride,
  });

  final String imageUrl;
  final ValueChanged<bool>? onOverlayVisibleChanged;
  final ImageTranslationOverlayStyle? overlayStyleOverride;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (imageUrl.isEmpty) return const SizedBox.shrink();

    final status = ref.watch(imageTranslationForUrlProvider(imageUrl));
    final overlayStyle =
        overlayStyleOverride ??
        ref.watch<ImageTranslationOverlayStyle>(
          imageTranslationSettingsProvider.select((s) => s.overlayStyle),
        );

    return switch (status) {
      ImageTranslationReady(:final result, visible: true)
          when result.blocks.isNotEmpty =>
        Positioned.fill(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final containerSize = Size(
                constraints.maxWidth,
                constraints.maxHeight,
              );
              if (containerSize.isEmpty) {
                return const SizedBox.shrink();
              }

              final layouts = computeTranslationOverlayLayouts(
                blocks: result.blocks,
                containerSize: containerSize,
                targetLanguage: result.targetLanguage,
              );

              return Stack(
                clipBehavior: Clip.none,
                children: [
                  for (final layout in layouts)
                    Positioned.fromRect(
                      rect: layout.rect,
                      child: _TranslatedTextOverlayBox(
                        layout: layout,
                        style: overlayStyle,
                        onShow: () => onOverlayVisibleChanged?.call(true),
                        onHide: () => onOverlayVisibleChanged?.call(false),
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      _ => const SizedBox.shrink(),
    };
  }
}

class _TranslatedTextOverlayBox extends StatefulWidget {
  const _TranslatedTextOverlayBox({
    required this.layout,
    required this.style,
    this.onShow,
    this.onHide,
  });

  final OverlayBlockLayout layout;
  final ImageTranslationOverlayStyle style;
  final VoidCallback? onShow;
  final VoidCallback? onHide;

  @override
  State<_TranslatedTextOverlayBox> createState() =>
      _TranslatedTextOverlayBoxState();
}

class _TranslatedTextOverlayBoxState extends State<_TranslatedTextOverlayBox> {
  final _scrollController = ScrollController();

  @override
  void dispose() {
    _scrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final block = widget.layout.block;
    final isMobile = isMobilePlatform();
    final theme = Kurumi.themeOf(context);
    final colorScheme = theme.colorScheme;

    return Anchor(
      triggerMode: isMobile
          ? const AnchorTriggerMode.tap(
              consumeOutsideTap: false,
            )
          : const AnchorTriggerMode.hover(
              waitDuration: Duration.zero,
            ),
      onShow: widget.onShow,
      onHide: widget.onHide,
      placement: isMobile ? Placement.bottomStart : Placement.bottom,
      transitionDuration: Duration.zero,
      transitionBuilder: (context, animation, child) => child!,
      viewPadding: const EdgeInsets.all(4),
      overlayBuilder: (context) => Material(
        type: MaterialType.transparency,
        child: Container(
          padding: const EdgeInsets.all(10),
          constraints: const BoxConstraints(
            maxWidth: _maxPopoverWidth,
            maxHeight: _maxPopoverHeight,
          ),
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(
              color: colorScheme.outlineVariant,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.2),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Scrollbar(
            controller: _scrollController,
            thumbVisibility: true,
            child: SingleChildScrollView(
              controller: _scrollController,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.t.image_translation.translated_text,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      IconButton(
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        tooltip: context.t.image_translation.copy_translation,
                        icon: const Icon(Icons.content_copy),
                        onPressed: () => AppClipboard.copyWithDefaultToast(
                          context,
                          block.translatedText,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    block.translatedText,
                    style: theme.textTheme.bodyMedium,
                  ),
                  const Divider(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          switch (block.sourceLanguage) {
                            final String lang when lang.isNotEmpty =>
                              '${context.t.image_translation.original_text} ($lang)',
                            _ => context.t.image_translation.original_text,
                          },
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      IconButton(
                        iconSize: 16,
                        visualDensity: VisualDensity.compact,
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        tooltip: context.t.image_translation.copy_original,
                        icon: const Icon(Icons.content_copy),
                        onPressed: () => AppClipboard.copyWithDefaultToast(
                          context,
                          block.originalText,
                        ),
                      ),
                    ],
                  ),
                  Text(
                    block.originalText,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      child: switch (widget.style) {
        ImageTranslationOverlayStyle.inline => Container(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 2),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.92),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: Colors.black.withValues(alpha: 0.16),
              width: 0.8,
            ),
          ),
          child: Text(
            block.translatedText,
            textAlign: TextAlign.center,
            overflow: TextOverflow.fade,
            style: TextStyle(
              fontSize: widget.layout.fontSize,
              height: 1.15,
              fontWeight: FontWeight.w500,
              color: Colors.black87,
            ),
          ),
        ),
        ImageTranslationOverlayStyle.box => Container(
          decoration: BoxDecoration(
            color: colorScheme.primary.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(4),
            border: Border.all(
              color: colorScheme.primary,
              width: 1.4,
            ),
          ),
        ),
      },
    );
  }
}
