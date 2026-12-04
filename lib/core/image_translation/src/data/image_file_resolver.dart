// Flutter imports:
import 'package:flutter/foundation.dart';

// Package imports:
import 'package:cache_manager/cache_manager.dart';
import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// Project imports:
import '../../../configs/config/types.dart';
import '../../../configs/network/providers.dart';
import '../../../ddos/handler/providers.dart';
import '../../../http/client/providers.dart';
import '../../../images/providers.dart';

Future<String?> resolveLocalImagePathForTranslation({
  required Ref ref,
  required BooruConfigAuth config,
  required String imageUrl,
  ImageCacheManager? imageCacheManager,
}) async {
  if (imageUrl.isEmpty) return null;

  final cacheManager =
      imageCacheManager ??
      ref.read<ImageCacheManager>(defaultImageCacheManagerProvider);
  final network = ref.read(networkSettingsProvider(config));
  final headers = ref.read(httpHeadersProvider(config));
  final imageRequest = network.resolveMedia(imageUrl, headers: headers);
  final requestUrl = imageRequest.url.isNotEmpty ? imageRequest.url : imageUrl;
  final cacheKey = cacheManager.generateCacheKey(requestUrl);

  final existingPath = await cacheManager.getCachedFilePath(cacheKey);
  if (existingPath != null) return existingPath;

  if (requestUrl != imageUrl) {
    final fallbackKey = cacheManager.generateCacheKey(imageUrl);
    final fallbackPath = await cacheManager.getCachedFilePath(fallbackKey);
    if (fallbackPath != null) return fallbackPath;
  }

  try {
    final dio = imageRequest.overridden
        ? ref.read(mediaOverrideDioProvider(config))
        : ref.read(dioForWidgetProvider(config));
    final requestHeaders = {
      ...imageRequest.headers,
      if (imageRequest.overridden)
        ...ref.read(cachedBypassDdosHeadersProvider(requestUrl)),
    };

    final response = await dio.get<List<int>>(
      requestUrl,
      options: Options(
        responseType: ResponseType.bytes,
        headers: requestHeaders,
      ),
    );
    final data = response.data;
    if (data == null || data.isEmpty) return null;

    await cacheManager.saveFile(cacheKey, Uint8List.fromList(data));
    return await cacheManager.getCachedFilePath(cacheKey);
  } catch (_) {
    return null;
  }
}
