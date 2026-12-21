import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

/// Keep full-size files in the disk cache, but decode only a card-sized image.
class CatalogThumbnail extends StatelessWidget {
  const CatalogThumbnail({
    super.key,
    required this.url,
    required this.placeholder,
    this.error,
    this.poster = false,
  });

  final String url;
  final Widget placeholder;
  final Widget? error;
  final bool poster;

  @override
  Widget build(BuildContext context) {
    if (url.isEmpty) return placeholder;
    final ratio = MediaQuery.devicePixelRatioOf(context);
    return LayoutBuilder(builder: (context, box) {
      // Share a cache entry between cards whose on-screen sizes differ slightly.
      final width = ((box.maxWidth * ratio / 128).ceil() * 128)
          .clamp(128, poster ? 640 : 1024);
      return Image(
        image: ResizeImage(CachedNetworkImageProvider(url), width: width),
        fit: BoxFit.cover,
        frameBuilder: (_, child, frame, __) =>
            frame == null ? placeholder : child,
        errorBuilder: (_, __, ___) => error ?? placeholder,
      );
    });
  }
}
