import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/theme.dart';

/// The app's own notice in the top-right corner, used when the system did
/// not show one (Android, or Windows with notifications unavailable). A new
/// link replaces the current notice; it closes by itself.
class LinkNoticePopup {
  static const visible = Duration(seconds: 4);
  OverlayEntry? _entry;
  Timer? _timer;

  void show(BuildContext context, String title, String body) {
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    hide();
    final entry = _entry = OverlayEntry(
        builder: (context) =>
            _NoticeCard(title: title, body: body, onClose: hide));
    overlay.insert(entry);
    _timer = Timer(visible, hide);
  }

  void hide() {
    _timer?.cancel();
    _timer = null;
    _entry?.remove();
    _entry = null;
  }
}

class _NoticeCard extends StatelessWidget {
  const _NoticeCard(
      {required this.title, required this.body, required this.onClose});
  final String title, body;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => SafeArea(
      child: Align(
          alignment: Alignment.topRight,
          child: Padding(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 360),
                  child: Material(
                      key: const ValueKey('link-notice'),
                      color: Colors.white,
                      shape: RoundedRectangleBorder(
                          side: const BorderSide(color: AppColors.accent),
                          borderRadius: BorderRadius.circular(12)),
                      child: Semantics(
                          liveRegion: true,
                          child: Padding(
                              padding: const EdgeInsets.fromLTRB(14, 10, 4, 10),
                              child: Row(children: [
                                const Icon(Icons.link_rounded,
                                    color: AppColors.accent),
                                const SizedBox(width: 10),
                                Flexible(
                                    child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                      Text(title,
                                          style: const TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.w700)),
                                      if (body.isNotEmpty)
                                        Text(body,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontSize: 12,
                                                color: AppColors.muted)),
                                    ])),
                                IconButton(
                                    tooltip: 'Fechar aviso',
                                    onPressed: onClose,
                                    icon: const Icon(Icons.close_rounded,
                                        size: 18, color: AppColors.secondary)),
                              ]))))))));
}
