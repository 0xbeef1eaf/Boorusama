// Package imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:i18n/i18n.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:oktoast/oktoast.dart';

// Project imports:
import '../../../configs/config/types.dart';
import '../../../posts/post/types.dart';
import '../providers/image_translation_controller.dart';
import '../providers/image_translation_providers.dart';
import 'image_translation_l10n.dart';
import 'image_translation_sheet.dart';

class ImageTranslationActionButtonWithProvider<T extends Post>
    extends ConsumerWidget {
  const ImageTranslationActionButtonWithProvider({
    required this.currentPost,
    required this.configBuilder,
    required this.imageUrlBuilder,
    super.key,
    this.imageCacheManager,
  });

  final ValueNotifier<T> currentPost;
  final BooruConfigAuth Function(T post) configBuilder;
  final String Function(T post) imageUrlBuilder;
  final ImageCacheManager? imageCacheManager;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isAvailable = ref.watch(isImageTranslationAvailableProvider);
    if (!isAvailable) {
      return const SizedBox.shrink();
    }

    return ValueListenableBuilder(
      valueListenable: currentPost,
      builder: (context, post, _) {
        if (post.isVideo) {
          return const SizedBox.shrink();
        }

        final imageUrl = imageUrlBuilder(post);
        if (imageUrl.isEmpty) {
          return const SizedBox.shrink();
        }

        final config = configBuilder(post);
        final status = ref.watch(imageTranslationForUrlProvider(imageUrl));

        return Padding(
          padding: const EdgeInsets.only(right: 8),
          child: ImageTranslationActionButton(
            status: status,
            onTranslate: () async {
              final nextStatus = await ref
                  .read(imageTranslationProvider.notifier)
                  .translate(
                    imageUrl: imageUrl,
                    config: config,
                    imageCacheManager: imageCacheManager,
                  );

              if (!context.mounted) return;

              switch (nextStatus) {
                case ImageTranslationEmpty():
                  showToast(
                    context.t.image_translation.no_text_found,
                    position: ToastPosition.bottom,
                    textPadding: const EdgeInsets.all(8),
                    duration: KurumiDurations.shortToast,
                  );
                case final ImageTranslationError err:
                  Kurumi.showErrorToast(
                    context,
                    imageTranslationErrorMessage(context, err),
                    duration: KurumiDurations.longToast,
                  );
                default:
                  break;
              }
            },
            onToggleVisibility: () => ref
                .read(imageTranslationProvider.notifier)
                .toggleVisibility(imageUrl),
            onLongPress: () => showImageTranslationSheet(
              context,
              imageUrl: imageUrl,
              config: config,
              imageCacheManager: imageCacheManager,
            ),
          ),
        );
      },
    );
  }
}

class ImageTranslationActionButton extends StatelessWidget {
  const ImageTranslationActionButton({
    required this.status,
    required this.onTranslate,
    required this.onToggleVisibility,
    required this.onLongPress,
    super.key,
  });

  final ImageTranslationStatus status;
  final VoidCallback onTranslate;
  final VoidCallback onToggleVisibility;
  final VoidCallback onLongPress;

  @override
  Widget build(BuildContext context) {
    final colorScheme = Kurumi.themeOf(context).colorScheme;

    return GestureDetector(
      onLongPress: onLongPress,
      child: KurumiCircularIconButton(
        onPressed: switch (status) {
          ImageTranslationLoading() => null,
          ImageTranslationReady() => onToggleVisibility,
          _ => onTranslate,
        },
        icon: switch (status) {
          ImageTranslationLoading() => const SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          ImageTranslationReady(visible: true) => Icon(
            Symbols.g_translate,
            color: colorScheme.primary,
          ),
          _ => const Icon(Symbols.g_translate),
        },
      ),
    );
  }
}
