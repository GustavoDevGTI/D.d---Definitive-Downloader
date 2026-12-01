import 'dart:async';
import 'dart:collection';
import 'package:flutter/foundation.dart';
import '../../../core/application/operation_message.dart';
import '../../downloads/download_cancellation.dart';
import '../../importing/collection_duplicates.dart' show ChooseDuplicate;
import '../../library/application/library_controller.dart';
import '../../library/domain/models.dart';
import '../data/music_search_service.dart';
import '../domain/music_search.dart';

/// Músicas → Pesquisar: finds songs by name or artist in Deezer, YouTube
/// Music, SoundCloud and YouTube. Nothing changes in the library until a
/// playlist action; a chosen result is that exact version (manual source).
class MusicSearchController extends ChangeNotifier {
  MusicSearchController(this.service, this.library);
  final MusicSearchService service;
  final LibraryController library;

  String query = '', message = '';
  bool searching = false, submitting = false;

  /// Shown section: null for every source.
  SearchSource? filter;
  final Map<SearchSource, List<Candidate>> results = {};
  final Map<SearchSource, String> failures = {};
  ArtistMatch? artist;

  /// Selected result ids, in the order they were checked.
  final LinkedHashSet<String> selected = LinkedHashSet<String>();
  DownloadCancellation? _cancellation;
  int _generation = 0;
  bool _disposed = false;

  bool get available => service.available;
  bool get busy => searching || submitting;
  bool get hasResults =>
      artist != null || results.values.any((list) => list.isNotEmpty);

  /// Results on screen: the artist's top tracks, then each source.
  List<SearchResult> get visible => [
        if (filter == null || filter == SearchSource.deezer)
          for (final c in artist?.top ?? const <Candidate>[])
            SearchResult(c, SearchSource.deezer, top: true),
        for (final source in SearchSource.values)
          if (filter == null || filter == source)
            for (final c in results[source] ?? const <Candidate>[])
              SearchResult(c, source),
      ];

  List<SearchResult> get chosen {
    final byId = {for (final r in visibleAll) r.id: r};
    return [
      for (final id in selected)
        if (byId[id] != null) byId[id]!
    ];
  }

  /// Every result, whatever the filter.
  List<SearchResult> get visibleAll => [
        for (final c in artist?.top ?? const <Candidate>[])
          SearchResult(c, SearchSource.deezer, top: true),
        for (final source in SearchSource.values)
          for (final c in results[source] ?? const <Candidate>[])
            SearchResult(c, source),
      ];

  Future<void> search(String text) async {
    final value = text.trim();
    if (busy) return;
    if (!available) {
      message = 'O motor de busca não está disponível neste dispositivo.';
      notifyListeners();
      return;
    }
    if (value.length < 2 || value.length > 300) {
      message = 'Digite de 2 a 300 caracteres.';
      notifyListeners();
      return;
    }
    final generation = ++_generation;
    final token = _cancellation = DownloadCancellation();
    query = value;
    searching = true;
    message = '';
    results.clear();
    failures.clear();
    selected.clear();
    artist = null;
    notifyListeners();
    Future<void> one(SearchSource source) async {
      try {
        final found = await service.search(source, value, cancellation: token);
        if (generation != _generation || _disposed) return;
        results[source] = closestFirst(value, found);
      } on DownloadCancelled {
        return;
      } catch (error) {
        if (generation != _generation || _disposed) return;
        failures[source] = operationMessage(error);
      }
      notifyListeners();
    }

    Future<void> findArtist() async {
      try {
        final match = await service.artist(value);
        if (generation != _generation || _disposed || token.cancelled) return;
        artist = match;
        notifyListeners();
      } catch (_) {
        // The text search still works without the artist's top tracks.
      }
    }

    await Future.wait([
      for (final source in SearchSource.values) one(source),
      findArtist(),
    ]);
    if (generation != _generation || _disposed) return;
    searching = false;
    _cancellation = null;
    if (token.cancelled) {
      message = 'Pesquisa cancelada.';
    } else if (!hasResults) {
      message = failures.length == SearchSource.values.length
          ? 'Não foi possível pesquisar agora. Confira a conexão e tente de novo.'
          : 'Nada encontrado para “$value”.';
    }
    notifyListeners();
  }

  void cancel() => _cancellation?.cancelled = true;

  void setFilter(SearchSource? value) {
    filter = value;
    notifyListeners();
  }

  void select(SearchResult result, bool value) {
    if (submitting) return;
    value ? selected.add(result.id) : selected.remove(result.id);
    notifyListeners();
  }

  /// Checks or unchecks every result on screen, in the order shown.
  void selectAll(bool value) {
    if (submitting) return;
    final ids = visible.map((r) => r.id);
    value ? selected.addAll(ids) : selected.removeAll(ids);
    notifyListeners();
  }

  void selectTop() {
    if (submitting) return;
    selected.addAll(visibleAll.where((r) => r.top).map((r) => r.id));
    notifyListeners();
  }

  void clear() {
    if (busy) return;
    ++_generation;
    query = '';
    message = '';
    results.clear();
    failures.clear();
    selected.clear();
    artist = null;
    filter = null;
    notifyListeners();
  }

  /// One link per line, in the order checked.
  String get _links =>
      chosen.map((result) => result.candidate.pageUrl).join('\n');

  Future<T?> _submit<T>(Future<T?> Function(List<SearchResult>) action) async {
    final picked = chosen;
    if (busy || picked.isEmpty || library.busy) return null;
    submitting = true;
    message = '';
    notifyListeners();
    try {
      return await action(picked);
    } catch (error) {
      message = operationMessage(error);
      return null;
    } finally {
      submitting = false;
      if (!_disposed) notifyListeners();
    }
  }

  /// Ids of the playlist's songs, read 100 at a time (up to 10.000).
  Future<Set<int>> _trackIds(int collectionId) async {
    final ids = <int>{};
    for (var offset = 0; offset < 10000; offset += 100) {
      final page = await library.repository
          .page(collectionId, offset: offset, limit: 100);
      ids.addAll(page.items.map((track) => track.id));
      if (page.items.length < 100 || offset + 100 >= page.total) break;
    }
    return ids;
  }

  /// Adds the chosen songs to the end of [playlist], through the same review
  /// of repeated songs as Adicionar links; [download] starts them afterwards.
  Future<bool> addToPlaylist(Collection playlist,
          {bool download = false,
          ChooseDuplicate? chooseDuplicate,
          Future<void> Function(List<Track>)? beforeRemoval}) async =>
      await _submit((picked) async {
        final before = await _trackIds(playlist.id);
        final added = await library.addLinks(playlist.id, _links,
            chooseDuplicate: chooseDuplicate, beforeRemoval: beforeRemoval);
        if (!added) {
          message = library.message;
          return false;
        }
        final fresh =
            (await _trackIds(playlist.id)).difference(before).toList();
        selected.clear();
        message = _added(picked.length, playlist.name);
        if (download && fresh.isNotEmpty) {
          final started = await library.startDownloads(queueIds: fresh);
          message += started ? ' Download iniciado.' : ' ${library.message}';
        }
        return true;
      }) ??
      false;

  /// Creates `<root>/<name>` with the chosen songs, in the order checked.
  Future<Collection?> newPlaylist(String name,
          {String root = '', bool download = false}) =>
      _submit((picked) async {
        final id = await library.createPlaylist(name, link: _links);
        if (root.isNotEmpty) await library.setCollectionRoot(id, root);
        final created = await library.repository.collectionById(id);
        selected.clear();
        message = 'Playlist “${created?.name ?? name}” criada com '
            '${picked.length == 1 ? '1 música' : '${picked.length} músicas'}.';
        if (download) {
          final ids = (await _trackIds(id)).toList();
          final started =
              ids.isNotEmpty && await library.startDownloads(queueIds: ids);
          message += started ? ' Download iniciado.' : ' ${library.message}';
        }
        return created;
      });

  static String _added(int count, String playlist) => count == 1
      ? '1 música adicionada a “$playlist”.'
      : '$count músicas adicionadas a “$playlist”.';

  String get suggestedName => artist?.name ?? query;

  @override
  void dispose() {
    _disposed = true;
    cancel();
    super.dispose();
  }
}
