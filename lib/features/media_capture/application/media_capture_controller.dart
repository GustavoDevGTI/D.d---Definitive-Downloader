import 'dart:async';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import '../../../core/application/operation_message.dart';
import '../../audio_capture/application/audio_capture_controller.dart'
    show CaptureLoginRequest;
import '../../audio_capture/domain/capture_login.dart';
import '../../downloads/download_cancellation.dart';
import '../../downloads/download_file_name.dart';
import '../domain/media_capture.dart';
import '../data/clipboard_reader.dart';
import '../data/link_notice.dart';
import '../data/shared_media_links.dart';
import 'link_grabber.dart';
import 'media_downloads_controller.dart';

enum GrabbedLinkState { waiting, analyzing, done, failed }

class GrabbedLink {
  GrabbedLink(this.url);
  final Uri url;
  GrabbedLinkState state = GrabbedLinkState.waiting;
  String detail = '';
}

/// Vídeos e Fotos → Capturar mídias: analyzes pages, typed or copied, and
/// queues the chosen photos/videos with or without a media playlist.
class MediaCaptureController extends ChangeNotifier {
  MediaCaptureController(this.downloads,
      {ClipboardReader? clipboard,
      this.notice = const LinkNotice(),
      this.shared,
      Duration interval = const Duration(milliseconds: 800)}) {
    grabber = LinkGrabber(_grabbed, reader: clipboard, interval: interval);
    shared?.addListener(_takeShared);
    unawaited(_takeShared());
  }
  final MediaDownloadsController downloads;
  final LinkNotice notice;

  /// Android: links sent from other apps (share target, notification button).
  final SharedMediaLinks? shared;
  late final LinkGrabber grabber;
  CaptureLoginRequest? requestLogin;
  static const maxGrabbed = 200;

  final List<MediaPage> pages = [];
  final Set<String> selected = {};
  final List<GrabbedLink> grabbed = [];
  String message = '', stage = '';

  /// Folder chosen only for this capture; empty uses the default folder.
  String destinationRoot = '';

  /// Resolution limit for the next downloads (0 keeps the original).
  int maxHeight = 0;

  /// Notice the app shows itself when the system did not show one. Each new
  /// link replaces it; [noticeRevision] changes on every link received.
  String noticeTitle = '', noticeBody = '';
  int noticeRevision = 0;

  /// False when Android did not allow the link capture notification.
  bool captureNotification = false;
  bool analyzing = false, submitting = false;
  bool _disposed = false;
  DownloadCancellation? _cancellation;

  bool get busy => analyzing || submitting;
  bool get available => downloads.available;
  bool get grabbing => grabber.active;
  List<CapturedMedia> get items => [for (final page in pages) ...page.items];
  bool get hasItems => pages.isNotEmpty;

  String get root => destinationRoot.isEmpty ? downloads.root : destinationRoot;

  /// Where the selection goes without a playlist: one folder per page, named
  /// after the media (one item) or the page (several).
  String get destinationPreview {
    final groups = _selectedByPage();
    if (groups.isEmpty) return root;
    if (groups.length > 1) return root;
    final entry = groups.entries.single;
    return p.join(root, safeSegment(_folderName(entry.key, entry.value)));
  }

  void select(String id, bool value) {
    if (busy) return;
    value ? selected.add(id) : selected.remove(id);
    notifyListeners();
  }

  void selectAll(bool value) {
    if (busy) return;
    selected.clear();
    if (value) selected.addAll(items.map((item) => item.id));
    notifyListeners();
  }

  void selectKind(MediaKind kind) {
    if (busy) return;
    selected
      ..clear()
      ..addAll(items.where((item) => item.kind == kind).map((item) => item.id));
    notifyListeners();
  }

  void setMaxHeight(int value) {
    if (busy || (value != 0 && !mediaLimits.contains(value))) return;
    maxHeight = value;
    notifyListeners();
  }

  int get waitingLinks =>
      grabbed.where((link) => link.state == GrabbedLinkState.waiting).length;

  void useFolderForThisCapture(String path) {
    if (busy) return;
    destinationRoot = path;
    notifyListeners();
  }

  void useDefaultFolder() {
    if (busy || destinationRoot.isEmpty) return;
    destinationRoot = '';
    notifyListeners();
  }

  void discardSelected() => _discard({...selected});

  void discard(String id) => _discard({id});

  void _discard(Set<String> ids) {
    if (busy || ids.isEmpty) return;
    for (var i = pages.length - 1; i >= 0; i--) {
      final page = pages[i];
      final remaining =
          page.items.where((item) => !ids.contains(item.id)).toList();
      if (remaining.isEmpty) {
        pages.removeAt(i);
      } else if (remaining.length != page.items.length) {
        pages[i] = MediaPage(
            title: page.title,
            url: page.url,
            items: List.unmodifiable(remaining),
            truncated: page.truncated);
      }
    }
    selected.removeAll(ids);
    message = '';
    notifyListeners();
  }

  void clear() {
    if (busy) return;
    pages.clear();
    selected.clear();
    grabbed.removeWhere((link) => link.state != GrabbedLinkState.analyzing);
    message = '';
    notifyListeners();
  }

  Future<void> analyze(String url) async {
    if (busy) return;
    if (!available) {
      message = 'O motor de captura não está disponível neste dispositivo.';
      notifyListeners();
      return;
    }
    await _analyze(url);
    if (!_disposed) unawaited(_nextGrabbed());
  }

  Future<bool> _analyze(String url) async {
    analyzing = true;
    message = '';
    stage = 'Analisando página…';
    final token = _cancellation = DownloadCancellation();
    notifyListeners();
    void onStage(String value) {
      if (_disposed || token.cancelled) return;
      stage = value;
      notifyListeners();
    }

    try {
      final platform = CapturePlatform.forUrl(url);
      final saved =
          platform == null ? null : await downloads.sessions.read(platform);
      MediaPage found;
      try {
        found = await downloads.service!.analyze(url,
            cancellation: token, onStage: onStage, session: saved);
      } on CaptureLoginRequired catch (login) {
        if (login.rejected) await downloads.sessions.clear(login.platform);
        found = await _login(url, login.platform, token, onStage);
      }
      token.check();
      if (_disposed) return false;
      _add(found);
      return true;
    } on DownloadCancelled {
      message = 'Análise cancelada.';
      return false;
    } catch (error) {
      message = operationMessage(error);
      return false;
    } finally {
      analyzing = false;
      stage = '';
      _cancellation = null;
      if (!_disposed) notifyListeners();
    }
  }

  /// Keeps one entry per page and one per media across pages.
  void _add(MediaPage found) {
    pages.removeWhere((page) => page.url == found.url);
    final known = items.map((item) => item.id).toSet();
    final fresh =
        found.items.where((item) => !known.contains(item.id)).toList();
    if (fresh.isEmpty) {
      message = 'As mídias desta página já estão na lista.';
      return;
    }
    pages.add(MediaPage(
        title: found.title,
        url: found.url,
        items: List.unmodifiable(fresh),
        truncated: found.truncated));
    selected.addAll(fresh.map((item) => item.id));
  }

  Future<MediaPage> _login(String url, CapturePlatform platform,
      DownloadCancellation token, void Function(String) onStage) async {
    final ask = requestLogin;
    if (ask == null) {
      throw FormatException(
          'O ${platform.label} pediu login para liberar este conteúdo.');
    }
    stage = 'Entre no ${platform.label} para continuar';
    notifyListeners();
    MediaPage? verified;
    final session = await ask(platform, (cookies) async {
      token.check();
      try {
        verified = await downloads.service!.analyze(url,
            cancellation: token, onStage: onStage, session: cookies);
        return true;
      } on CaptureLoginRequired {
        return false;
      }
    });
    token.check();
    final result = verified;
    if (session == null || result == null) {
      throw FormatException(
          'Login no ${platform.label} cancelado. Nada foi capturado.');
    }
    await downloads.sessions.write(platform, session);
    return result;
  }

  void cancel() => _cancellation?.cancelled = true;

  // ---- Link capture from the clipboard ----

  Future<void> startGrabbing() async {
    if (grabbing || !available) return;
    await grabber.start();
    message = '';
    notifyListeners();
    final shared = this.shared;
    if (shared != null) {
      captureNotification = await shared.notification(true);
      if (!_disposed) notifyListeners();
    }
  }

  void stopGrabbing() {
    grabber.stop();
    unawaited(shared?.notification(false));
    captureNotification = false;
    notifyListeners();
  }

  /// Links sent from other apps go to the same queue, in order. The native
  /// side already confirmed them with a message and the chime.
  Future<void> _takeShared() async {
    final shared = this.shared;
    if (shared == null || _disposed) return;
    for (final text in await shared.take()) {
      if (_disposed) return;
      _grabbed(linksIn(text), announce: false);
    }
  }

  void _grabbed(List<Uri> links, {bool announce = true}) {
    final known = {
      for (final link in grabbed) link.url.toString(),
      for (final page in pages) page.url,
    };
    final added = <Uri>[];
    for (final link in links) {
      if (grabbed.length >= maxGrabbed) break;
      if (known.add(link.toString())) {
        grabbed.add(GrabbedLink(link));
        added.add(link);
      }
    }
    if (added.isEmpty) return;
    notifyListeners();
    if (announce) unawaited(_announce(added));
    unawaited(_nextGrabbed());
  }

  /// Confirms the copy at once, before the analysis; the next copy replaces
  /// this notice.
  Future<void> _announce(List<Uri> added) async {
    final last = added.last;
    final address = '${last.host}${last.path == '/' ? '' : last.path}';
    final waiting = waitingLinks;
    final title =
        added.length == 1 ? 'Link recebido' : '${added.length} links recebidos';
    final body = [
      address.length > 80 ? '${address.substring(0, 79)}…' : address,
      if (waiting > 1) '$waiting na fila de análise',
    ].join(' · ');
    final shown = await notice.received(title, body);
    if (_disposed || shown) return;
    noticeTitle = title;
    noticeBody = body;
    noticeRevision++;
    notifyListeners();
  }

  /// Analyzes the copied links one by one, after any typed analysis.
  Future<void> _nextGrabbed() async {
    while (!_disposed && !busy) {
      final next = grabbed
          .where((link) => link.state == GrabbedLinkState.waiting)
          .firstOrNull;
      if (next == null) return;
      next.state = GrabbedLinkState.analyzing;
      notifyListeners();
      final before = items.length;
      final ok = await _analyze(next.url.toString());
      if (_disposed) return;
      final added = items.length - before;
      next.state = ok ? GrabbedLinkState.done : GrabbedLinkState.failed;
      next.detail = ok
          ? (added == 1 ? '1 mídia' : '$added mídias')
          : (message.isEmpty ? 'Falhou' : message);
      if (!ok) message = '';
      notifyListeners();
    }
  }

  void forgetGrabbed() {
    grabbed.removeWhere((link) => link.state != GrabbedLinkState.analyzing);
    notifyListeners();
  }

  // ---- Queueing ----

  Map<MediaPage, List<CapturedMedia>> _selectedByPage() => {
        for (final page in pages)
          if (page.items.any((item) => selected.contains(item.id)))
            page:
                page.items.where((item) => selected.contains(item.id)).toList()
      };

  static String _folderName(MediaPage page, List<CapturedMedia> chosen) =>
      chosen.length == 1 ? chosen.single.title : page.title;

  Future<bool> _submit(Future<String> Function() action) async {
    if (busy || selected.isEmpty) return false;
    submitting = true;
    message = '';
    notifyListeners();
    try {
      message = await action();
      final queued = {...selected};
      selected.clear();
      _discardQueued(queued);
      return true;
    } catch (error) {
      message = operationMessage(error);
      return false;
    } finally {
      submitting = false;
      if (!_disposed) notifyListeners();
    }
  }

  void _discardQueued(Set<String> ids) {
    submitting = false;
    _discard(ids);
  }

  /// Without a playlist: one folder per page under the chosen location.
  Future<bool> download() => _submit(() async {
        final drafts = <MediaDraft>[];
        for (final entry in _selectedByPage().entries) {
          final folder = await downloads.reserveFolder(
              root, _folderName(entry.key, entry.value));
          drafts.addAll(entry.value
              .map((item) => MediaDraft(item, folder, maxHeight: maxHeight)));
        }
        await downloads.enqueue(drafts);
        return _queuedMessage(drafts.length);
      });

  /// Creates a media playlist in `<location>/<name>` and queues the selection.
  Future<bool> downloadToNewPlaylist(String name, {int? color}) =>
      _submit(() async {
        final playlist =
            await downloads.createPlaylist(name, root, color: color);
        await downloads.enqueue(_drafts(playlist));
        return '${_queuedMessage(selected.length)} Playlist “${playlist.name}”.';
      });

  /// Queues the selection into an existing media playlist and its folder.
  Future<bool> downloadToPlaylist(MediaPlaylist playlist) => _submit(() async {
        await downloads.enqueue(_drafts(playlist));
        return '${_queuedMessage(selected.length)} Playlist “${playlist.name}”.';
      });

  List<MediaDraft> _drafts(MediaPlaylist playlist) => [
        for (final item in items)
          if (selected.contains(item.id))
            MediaDraft(item, playlist.folder,
                playlistId: playlist.id, maxHeight: maxHeight)
      ];

  String suggestedPlaylistName() {
    final groups = _selectedByPage();
    if (groups.length == 1) {
      final entry = groups.entries.single;
      return _folderName(entry.key, entry.value);
    }
    return pages.isEmpty ? 'Mídias' : pages.first.title;
  }

  static String _queuedMessage(int count) => count == 1
      ? '1 mídia enviada para Downloads.'
      : '$count mídias enviadas para Downloads.';

  @override
  void dispose() {
    _disposed = true;
    grabber.stop();
    shared?.removeListener(_takeShared);
    if (captureNotification) unawaited(shared?.notification(false));
    cancel();
    super.dispose();
  }
}
