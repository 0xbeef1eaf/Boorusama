// Package imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:foundation/foundation.dart';
import 'package:kurumi/kurumi.dart';
import 'package:kurumi/material.dart';

// Project imports:
import '../../../../configs/config/types.dart';
import '../../../../image_translation/providers.dart';
import '../../../../image_translation/widgets.dart';
import '../../../../images/booru_image.dart';
import '../../../../notes/note/providers.dart';
import '../../../../notes/note/types.dart';
import '../../../../notes/note/widgets.dart';
import '../../../listing/providers.dart';
import '../../../listing/types.dart';
import '../../../post/types.dart';
import '../providers/note_overlay_provider.dart';

typedef PostDetailsPlaceholderMediaBuilder<T extends Post> =
    GridThumbnailMedia Function(T post);

class PostDetailsImage<T extends Post> extends ConsumerStatefulWidget {
  const PostDetailsImage({
    required this.config,
    required this.imageUrlBuilder,
    required this.mediaAspectRatioBuilder,
    required this.placeholderMediaBuilder,
    required this.post,
    super.key,
    this.heroTag,
    this.imageCacheManager,
    this.isPageSettled = false,
  });

  final BooruConfigAuth config;
  final String? heroTag;
  final String Function(T post)? imageUrlBuilder;
  final double? Function(T post)? mediaAspectRatioBuilder;
  final PostDetailsPlaceholderMediaBuilder<T>? placeholderMediaBuilder;
  final ImageCacheManager? imageCacheManager;
  final T post;
  final bool isPageSettled;

  @override
  ConsumerState<PostDetailsImage<T>> createState() =>
      _PostDetailsImageState<T>();
}

class _PostDetailsImageState<T extends Post>
    extends ConsumerState<PostDetailsImage<T>> {
  String? _lastAutoTranslatedKey;

  @override
  Widget build(BuildContext context) {
    final effectiveImageUrl = widget.imageUrlBuilder != null
        ? widget.imageUrlBuilder!(widget.post)
        : widget.post.thumbnailImageUrl;

    _maybeScheduleAutoTranslate(effectiveImageUrl);

    final metadataAspectRatio =
        widget.mediaAspectRatioBuilder?.call(widget.post) ??
        widget.post.effectiveSampleAspectRatio;
    final translationAspectRatio = ref.watch(
      imageTranslationAspectRatioProvider(effectiveImageUrl),
    );
    final aspectRatio = metadataAspectRatio ?? translationAspectRatio;

    if (aspectRatio == null) {
      return RawPostDetailsImage(
        config: widget.config,
        post: widget.post,
        heroTag: widget.heroTag,
        imageUrlBuilder: widget.imageUrlBuilder,
        mediaAspectRatioBuilder: widget.mediaAspectRatioBuilder,
        placeholderMediaBuilder: widget.placeholderMediaBuilder,
        imageCacheManager: widget.imageCacheManager,
      );
    }

    final noteOverlayNotifier = ref.watch(
      noteOverlayProvider((widget.config, widget.post)).notifier,
    );

    return AspectRatio(
      aspectRatio: aspectRatio,
      child: Stack(
        children: [
          RawPostDetailsImage(
            config: widget.config,
            post: widget.post,
            heroTag: widget.heroTag,
            imageUrlBuilder: widget.imageUrlBuilder,
            mediaAspectRatioBuilder: widget.mediaAspectRatioBuilder,
            placeholderMediaBuilder: widget.placeholderMediaBuilder,
            imageCacheManager: widget.imageCacheManager,
          ),
          ..._buildNotes(),
          PostImageTranslationOverlay(
            imageUrl: effectiveImageUrl,
            onOverlayVisibleChanged: noteOverlayNotifier.setVisible,
          ),
        ],
      ),
    );
  }

  void _maybeScheduleAutoTranslate(String imageUrl) {
    if (!widget.isPageSettled || widget.post.isVideo || imageUrl.isEmpty) {
      return;
    }

    final translationSettings = ref.watch(imageTranslationSettingsProvider);
    if (!translationSettings.enabled || !translationSettings.autoTranslate) {
      return;
    }

    final capabilities = ref
        .watch(onDeviceTranslationCapabilitiesProvider)
        .valueOrNull;
    if (capabilities == null || !capabilities.canTranslate) return;

    final status = ref.watch(imageTranslationForUrlProvider(imageUrl));
    if (status is! ImageTranslationIdle) return;

    final targetLanguage = ref.watch(
      effectiveImageTranslationLanguageProvider,
    );
    final autoKey = '$imageUrl|$targetLanguage';
    if (_lastAutoTranslatedKey == autoKey) return;
    _lastAutoTranslatedKey = autoKey;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref
          .read(imageTranslationProvider.notifier)
          .translate(
            imageUrl: imageUrl,
            config: widget.config,
            imageCacheManager: widget.imageCacheManager,
          );
    });
  }

  List<Widget> _buildNotes() {
    final params = (widget.config, widget.post);
    final noteState = ref.watch(notesControllerProvider(widget.post));
    final notes = ref.watch(currentNotesProvider(params)) ?? <Note>[].lock;
    final noteOverlayNotifier = ref.watch(noteOverlayProvider(params).notifier);

    return [
      if (noteState.enableNotes)
        ...notes.map(
          (note) => LayoutBuilder(
            builder: (context, constraints) => PostNote(
              note: note.adjust(
                width: widget.post.width,
                height: widget.post.height,
                widthConstraint: constraints.maxWidth,
                heightConstraint: constraints.maxHeight,
              ),
              onShow: () {
                noteOverlayNotifier.setVisible(true);
              },
              onHide: () {
                noteOverlayNotifier.setVisible(false);
              },
            ),
          ),
        ),
    ];
  }
}

class RawPostDetailsImage<T extends Post> extends ConsumerWidget {
  const RawPostDetailsImage({
    required this.config,
    required this.post,
    super.key,
    this.heroTag,
    this.imageUrlBuilder,
    this.mediaAspectRatioBuilder,
    this.placeholderMediaBuilder,
    this.imageCacheManager,
    this.fit,
  });

  final BooruConfigAuth config;
  final String? heroTag;
  final String Function(T post)? imageUrlBuilder;
  final double? Function(T post)? mediaAspectRatioBuilder;
  final PostDetailsPlaceholderMediaBuilder<T>? placeholderMediaBuilder;
  final ImageCacheManager? imageCacheManager;
  final T post;
  final BoxFit? fit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final imageUrl = imageUrlBuilder != null
        ? imageUrlBuilder!(post)
        : post.thumbnailImageUrl;
    final aspectRatio =
        mediaAspectRatioBuilder?.call(post) ??
        post.effectiveThumbnailAspectRatio;

    if (imageUrl.isEmpty) {
      return NullableAspectRatio(
        aspectRatio: aspectRatio,
        child: const KurumiImagePlaceholder(
          borderRadius: BorderRadius.zero,
        ),
      );
    }

    final gridThumbnailUrlBuilder = ref.watch(
      gridThumbnailUrlGeneratorProvider(config),
    );
    final gridThumbnailSettings = ref.watch(
      gridThumbnailSettingsProvider(config),
    );
    final gridMedia = gridThumbnailUrlBuilder.resolve(
      post,
      settings: gridThumbnailSettings,
    );
    final placeholderMedia = placeholderMediaBuilder?.call(post) ?? gridMedia;
    final usesPrimaryPlaceholderUrl = placeholderMedia.url.isNotEmpty;
    final placeholderImageUrl = usesPrimaryPlaceholderUrl
        ? placeholderMedia.url
        : placeholderMedia.placeholderUrl;
    final placeholderAspectRatio = usesPrimaryPlaceholderUrl
        ? placeholderMedia.aspectRatio
        : placeholderMedia.placeholderAspectRatio ??
              placeholderMedia.aspectRatio;

    final image = BooruImage(
      config: config,
      imageUrl: imageUrl,
      placeholderUrl: placeholderImageUrl,
      placeholderAspectRatio: placeholderAspectRatio,
      placeholderFit: placeholderMedia.placeholderFit,
      aspectRatio: aspectRatio,
      forceCover: aspectRatio != null,
      imageHeight: post.height,
      imageWidth: post.width,
      forceFill: true,
      fit: fit,
      borderRadius: BorderRadius.zero,
      forceLoadPlaceholder: true,
      hideMismatchedPlaceholder: true,
      imageCacheManager: imageCacheManager,
    );

    return KurumiHero(
      tag: heroTag,
      child: aspectRatio != null
          ? AspectRatio(
              aspectRatio: aspectRatio,
              child: image,
            )
          : LayoutBuilder(
              builder: (context, constraints) => image,
            ),
    );
  }
}
