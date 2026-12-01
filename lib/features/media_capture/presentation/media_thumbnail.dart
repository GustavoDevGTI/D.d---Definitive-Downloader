import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../data/media_previews.dart';
import '../domain/media_capture.dart';

/// Preview of a found photo/video; the media icon when it cannot load.
class MediaThumbnail extends StatefulWidget {
  const MediaThumbnail(
      {super.key,
      required this.previews,
      required this.url,
      required this.kind,
      this.pageUrl = '',
      this.width = 72,
      this.height = 54});
  final MediaPreviews previews;
  final String url, pageUrl;
  final MediaKind kind;
  final double width, height;
  @override
  State<MediaThumbnail> createState() => _MediaThumbnailState();
}

class _MediaThumbnailState extends State<MediaThumbnail> {
  late Future<Uint8List?> _bytes;

  @override
  void initState() {
    super.initState();
    _bytes = widget.previews.load(widget.url, pageUrl: widget.pageUrl);
  }

  @override
  void didUpdateWidget(MediaThumbnail old) {
    super.didUpdateWidget(old);
    if (old.url != widget.url) {
      _bytes = widget.previews.load(widget.url, pageUrl: widget.pageUrl);
    }
  }

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
        widget.kind == MediaKind.video
            ? Icons.movie_outlined
            : Icons.image_outlined,
        color: AppColors.secondary);
    return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Container(
            width: widget.width,
            height: widget.height,
            color: AppColors.surface,
            alignment: Alignment.center,
            child: FutureBuilder<Uint8List?>(
                future: _bytes,
                builder: (context, snapshot) {
                  final bytes = snapshot.data;
                  if (bytes == null) return icon;
                  return Stack(fit: StackFit.expand, children: [
                    Image.memory(bytes,
                        fit: BoxFit.cover,
                        gaplessPlayback: true,
                        cacheWidth: (widget.width * 2).round(),
                        errorBuilder: (context, error, stack) =>
                            Center(child: icon)),
                    if (widget.kind == MediaKind.video)
                      const Center(
                          child: Icon(Icons.play_circle_fill_rounded,
                              color: Colors.white70, size: 22)),
                  ]);
                })));
  }
}
