import 'dart:async';
import '../data/clipboard_reader.dart';
import '../domain/media_capture.dart';

/// While on, reads every new copy and hands over the links found in it.
/// The first reading only marks what was already copied.
class LinkGrabber {
  LinkGrabber(this.onLinks,
      {ClipboardReader? reader,
      this.interval = const Duration(milliseconds: 800)})
      : reader = reader ?? const ClipboardReader();
  final void Function(List<Uri> links) onLinks;
  final ClipboardReader reader;
  final Duration interval;
  Timer? _timer;
  int? _stamp;
  String? _text;
  bool _reading = false, _primed = false;

  bool get active => _timer != null;

  Future<void> start() async {
    if (active) return;
    _primed = false;
    _timer = Timer.periodic(interval, (_) => unawaited(check()));
    await check();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
  }

  /// One reading; public for tests.
  Future<void> check() async {
    if (_reading) return;
    _reading = true;
    try {
      final stamp = await reader.stamp();
      if (stamp != null && _primed && stamp == _stamp) return;
      // Android hides the clipboard while the app is in the background
      // (stamp 0, no text): skip without forgetting what was already seen,
      // so an old copy does not look new when the app returns.
      if (_primed && stamp == 0) return;
      final text = await reader.text();
      if (_primed && text == null) return;
      final changed = text != _text || (stamp != null && stamp != _stamp);
      final first = !_primed;
      _stamp = stamp;
      _text = text;
      _primed = true;
      if (first || !changed || text == null || text.length > 20000) return;
      final links = linksIn(text);
      if (links.isNotEmpty && active) onLinks(links);
    } catch (_) {
      // The clipboard can be busy with another app; try on the next tick.
    } finally {
      _reading = false;
    }
  }
}
