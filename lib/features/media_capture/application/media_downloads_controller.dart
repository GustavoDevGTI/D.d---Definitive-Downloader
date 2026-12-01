import 'dart:async';
import 'package:flutter/foundation.dart';
import '../../../core/application/operation_message.dart';
import '../../audio_capture/data/capture_sessions.dart';
import '../../audio_capture/domain/capture_login.dart';
import '../../downloads/download_cancellation.dart';
import '../../downloads/transfer_progress.dart';
import '../data/media_capture_service.dart';
import '../data/media_files.dart';
import '../data/media_repository.dart';
import '../domain/media_capture.dart';

/// Queue of captured photos/videos for Vídeos e Fotos → Downloads. One item
/// is received at a time; each one goes to its own folder.
class MediaDownloadsController extends ChangeNotifier {
  MediaDownloadsController(
      {required this.repository,
      required this.service,
      required this.sessions,
      required Future<String> Function() defaultRoot,
      this.files = const MediaFiles(),
      this.canChooseFolder = true})
      : _defaultRoot = defaultRoot;
  final MediaRepository repository;
  final MediaCaptureService? service;
  final CaptureSessionStore sessions;
  final MediaFiles files;
  final Future<String> Function() _defaultRoot;

  /// Android keeps media in the app's media folder in this version.
  final bool canChooseFolder;

  List<MediaDownload> items = const [];
  List<MediaPlaylist> playlists = const [];

  /// Media in Downloads without a playlist.
  int looseCount = 0;

  /// Playlist chosen in Coleções to receive the next capture.
  MediaPlaylist? captureTarget;

  /// Changes whenever the records change, so open lists reload.
  int revision = 0;

  /// Folder that receives captures without a playlist or a chosen folder.
  String root = '';
  bool customRoot = false;
  String message = '';
  bool running = false;
  int? currentId;
  TransferProgress? progress;
  DownloadCancellation? _cancellation;
  bool _stopRequested = false, _disposed = false, _loaded = false;

  bool get available => service?.engine.available == true;
  int get active => items
      .where((item) =>
          item.status == MediaDownloadStatus.queued ||
          item.status == MediaDownloadStatus.downloading)
      .length;

  Future<void> load() async {
    try {
      if (!_loaded) {
        _loaded = true;
        await repository.recover();
      }
      final saved = canChooseFolder
          ? await repository.preference(MediaRepository.rootPreference)
          : null;
      root = saved ?? await _defaultRoot();
      customRoot = saved != null;
      await reload();
    } catch (error) {
      message = operationMessage(error);
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> reload() async {
    final next = await repository.downloads();
    final lists = await repository.playlists();
    final loose = await repository.looseCount();
    if (_disposed) return;
    items = next;
    playlists = lists;
    looseCount = loose;
    final target = captureTarget;
    captureTarget = target == null
        ? null
        : lists.where((list) => list.id == target.id).firstOrNull;
    revision++;
    notifyListeners();
  }

  /// Items of one playlist, or without a playlist when [playlistId] is null.
  Future<List<MediaDownload>> itemsOf(int? playlistId) =>
      repository.playlistItems(playlistId);

  void captureInto(MediaPlaylist? playlist) {
    captureTarget = playlist;
    notifyListeners();
  }

  Future<void> setDefaultRoot(String? path) async {
    if (!canChooseFolder) return;
    await repository.setPreference(MediaRepository.rootPreference, path);
    await load();
  }

  /// `<root>/<name>`, numbered when the folder exists or is promised.
  Future<String> reserveFolder(String root, String name) async =>
      files.reserveFolder(root, name, await repository.usedFolders());

  Future<MediaPlaylist> createPlaylist(String name, String root,
      {int? color}) async {
    final folder = await reserveFolder(root, name.trim());
    final created = await repository.createPlaylist(name, folder, color: color);
    await reload();
    return created;
  }

  /// Name and color only; the folder and saved files do not change.
  Future<void> editPlaylist(
      MediaPlaylist playlist, String name, int color) async {
    await repository.editPlaylist(playlist.id, name, color);
    await reload();
  }

  /// Reserves `<root>/<name>` for what comes next. Saved files stay where
  /// they are. Returns the new folder.
  Future<String> movePlaylistFolder(MediaPlaylist playlist, String root) async {
    final folder = await reserveFolder(root, playlist.name);
    await repository.movePlaylistFolder(playlist.id, folder);
    await reload();
    return folder;
  }

  Future<void> deletePlaylist(MediaPlaylist playlist) async {
    await repository.deletePlaylist(playlist.id);
    await reload();
  }

  /// Moves media into [playlist], or out of playlists when null.
  Future<int> assign(List<int> ids, MediaPlaylist? playlist) async {
    final count = await repository.assign(ids, playlist);
    await reload();
    return count;
  }

  Future<void> enqueue(List<MediaDraft> drafts) async {
    await repository.enqueue(drafts);
    await reload();
    start();
  }

  /// Starts the worker; it ends when nothing is queued or after [stop].
  void start() {
    if (running || !available || _disposed) return;
    _stopRequested = false;
    running = true;
    notifyListeners();
    unawaited(_work());
  }

  Future<void> resume() async {
    final waiting = items
        .where((item) => item.status == MediaDownloadStatus.stopped)
        .map((item) => item.id)
        .toList();
    if (waiting.isNotEmpty) await repository.requeue(waiting);
    await reload();
    start();
  }

  /// Stops the current item and keeps the others for later.
  Future<void> stop() async {
    _stopRequested = true;
    _cancellation?.cancelled = true;
    await repository.stopQueued();
    await reload();
  }

  Future<void> retry(List<int> ids) async {
    final count = await repository.requeue(ids);
    await reload();
    if (count > 0) start();
  }

  Future<void> remove(List<int> ids) async {
    final count = await repository.remove(ids);
    message = count == 1
        ? '1 registro removido. O arquivo continua na pasta.'
        : '$count registros removidos. Os arquivos continuam nas pastas.';
    await reload();
  }

  Future<void> _work() async {
    try {
      while (!_stopRequested && !_disposed) {
        final item = await repository.claimNext();
        if (item == null) break;
        // The token exists from the claim on, so Parar always reaches it.
        final token = _cancellation = DownloadCancellation();
        if (_stopRequested) token.cancelled = true;
        currentId = item.id;
        progress = null;
        await reload();
        await _receive(item, token);
      }
    } catch (error) {
      message = operationMessage(error);
    } finally {
      running = false;
      currentId = null;
      progress = null;
      _cancellation = null;
      if (!_disposed) await reload();
    }
  }

  Future<void> _receive(MediaDownload item, DownloadCancellation token) async {
    final staging = await files.staging(item.folder);
    try {
      token.check();
      final platform = CapturePlatform.forUrl(item.pageUrl);
      List<SessionCookie>? session;
      if (platform != null) {
        try {
          session = await sessions.read(platform);
        } catch (_) {/* Unreadable vault: try without the session. */}
      }
      final received = await service!.download(item, staging.path,
          cancellation: token, session: session, onProgress: (value) {
        if (_disposed) return;
        progress = value;
        notifyListeners();
      });
      token.check();
      final path = await files.publish(
          received.path, item.folder, item.title, received.extension);
      await repository.complete(item, path, received.bytes,
          width: received.width, height: received.height, note: received.note);
    } on DownloadCancelled {
      await repository.finish(item.id, MediaDownloadStatus.stopped, '');
    } catch (error) {
      await repository.finish(
          item.id, MediaDownloadStatus.failed, operationMessage(error));
    } finally {
      await files.discard(staging);
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _cancellation?.cancelled = true;
    super.dispose();
  }
}
