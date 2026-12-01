import 'dart:async';
import '../../../core/application/operation_message.dart';
import '../../connections/application/music_account_access.dart';
import '../../connections/domain/music_account.dart';
import '../../downloads/download_cancellation.dart';
import '../../importing/managed_spotify_playlists.dart';
import '../../matching/music_resolver.dart';
import '../data/library_repository.dart';
import '../domain/models.dart';
import '../domain/preparation_progress.dart';
import 'library_music_sources.dart';

/// Owns conference scheduling, account gating, cancellation and progress.
/// The library observes it without managing the queue's internal state.
class PlaylistPreparation {
  PlaylistPreparation({
    required this.repository,
    required this.music,
    required this.sources,
    required this.accounts,
    required this.authorizePrimary,
    required this.onChanged,
    required this.onTrackChecked,
    required this.onSettled,
  });
  final LibraryRepository repository;
  final MusicResolver? music;
  final LibraryMusicSources Function() sources;
  final MusicAccountAccess? accounts;
  final Future<bool> Function() authorizePrimary;
  final void Function() onChanged;
  final Future<void> Function(Collection) onTrackChecked;
  final Future<void> Function(Collection, String, String, bool) onSettled;

  final _queue = <int, _Job>{};
  Future<void>? _running;
  Completer<void>? _finished;
  DownloadCancellation? _token;
  bool _disposed = false, _onlyPending = true;
  Collection? active;
  PreparationProgress? progress;
  String status = '';

  bool get running => _running != null;
  bool get blocksDownload =>
      running &&
      (!_onlyPending || _queue.values.any((job) => !job.onlyPending));
  bool get paused => _token?.pauseMode == true;
  bool get stopping => _token?.cancelled == true;
  int get waiting => _queue.length;
  Future<void> get done => _running ?? Future<void>.value();
  PreparationProgress? progressFor(int id) =>
      active?.id == id ? progress : null;
  String? labelFor(int id) => active?.id == id
      ? (paused ? 'Conferência pausada' : 'Em conferência')
      : _queue.containsKey(id)
          ? 'Na fila de conferência'
          : null;

  Future<void> enqueue(Collection collection,
      {required bool onlyPending,
      String importNotice = '',
      bool requested = false}) {
    if (_disposed ||
        music?.available != true ||
        collection.source == 'Exemplo local' ||
        active?.id == collection.id ||
        _queue.containsKey(collection.id)) {
      return done;
    }
    _queue[collection.id] =
        _Job(collection, onlyPending, requested, importNotice);
    _running ??= Future<void>.microtask(_run);
    onChanged();
    return done;
  }

  Future<void> _run() async {
    try {
      while (!_disposed && _queue.isNotEmpty) {
        await _prepare(_queue.remove(_queue.keys.first)!);
      }
    } finally {
      _running = null;
      status = '';
      if (!_disposed) onChanged();
    }
  }

  Future<void> _prepare(_Job job) async {
    final collection = job.collection;
    final finished = _finished = Completer<void>();
    final token = _token = DownloadCancellation();
    _onlyPending = job.onlyPending;
    active = collection;
    status = '${collection.name} · Conferindo correspondências…';
    var resultMessage = '';
    onChanged();
    try {
      final access = accounts;
      if (access != null &&
          !(job.onlyPending &&
              collection.source == ManagedSpotifyPlaylists.source) &&
          !access.connected(MusicAccount.deezer) &&
          await repository.needsSourcePreparation(collection.id) &&
          ((!job.requested && job.onlyPending && access.deezerDeferred) ||
              !await authorizePrimary())) {
        return;
      }
      token.check();
      final counts = await repository.sourcePreparationCounts(collection.id,
          onlyPending: job.onlyPending,
          deezerConnected: music!.connection.connected);
      token.check();
      if (counts.pending == 0) {
        resultMessage =
            'Não há faixas pendentes de conferência nesta playlist.';
        return;
      }
      progress = PreparationProgress(
          total: counts.total,
          checked: counts.total - counts.pending,
          measured: 0,
          elapsed: Duration.zero);
      if (!_disposed) onChanged();
      final result = await sources().prepare(collection, token,
          onlyPending: job.onlyPending, onChecked: (elapsed) async {
        final previous = progress!;
        progress = PreparationProgress(
            total: previous.total,
            checked: (previous.checked + 1).clamp(0, previous.total),
            measured: previous.measured + 1,
            elapsed: previous.elapsed + elapsed);
        if (!_disposed) {
          onChanged();
          await onTrackChecked(collection);
        }
      });
      resultMessage =
          '${collection.name} · ${result.prepared} faixa(s) preparada(s). ${result.review} para revisão.';
      if (collection.isPartial) {
        resultMessage +=
            '\nLeitura parcial: confira o total de faixas importadas.';
      }
    } on DownloadCancelled {
      resultMessage =
          '${collection.name} · Busca interrompida. As correspondências já conferidas foram mantidas.';
    } catch (error) {
      resultMessage = operationMessage(error);
    } finally {
      try {
        if (!_disposed) {
          await onSettled(
              collection, resultMessage, job.importNotice, _queue.isEmpty);
        }
      } finally {
        active = null;
        _token = null;
        progress = null;
        _finished = null;
        finished.complete();
      }
    }
  }

  /// Remove only this playlist, waiting for its work before a database DELETE.
  Future<void> remove(int id) async {
    _queue.remove(id);
    if (active?.id == id) {
      final finished = _finished;
      cancel();
      try {
        await finished?.future.timeout(const Duration(seconds: 15));
      } on TimeoutException {
        throw const FormatException(
            'A conferência ainda está sendo interrompida. Tente excluir novamente em instantes.');
      }
    }
    if (!_disposed) onChanged();
  }

  void cancel() {
    final token = _token;
    if (token == null) return;
    token.cancelled = true;
    status = 'Interrompendo a conferência atual…';
    if (!_disposed) onChanged();
  }

  void togglePause() {
    final token = _token;
    if (token == null || token.cancelled) return;
    token.pauseMode = !token.pauseMode;
    if (!_disposed) onChanged();
  }

  void dispose() {
    _disposed = true;
    _token?.cancelled = true;
    _queue.clear();
  }
}

class _Job {
  const _Job(
      this.collection, this.onlyPending, this.requested, this.importNotice);
  final Collection collection;
  final bool onlyPending, requested;
  final String importNotice;
}
