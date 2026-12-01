import 'dart:convert';
import '../../../core/network/bounded_http.dart';
import '../../downloads/download_cancellation.dart';
import '../../library/domain/models.dart';
import '../../matching/music_candidates.dart';
import '../../matching/music_engine.dart';
import '../domain/music_search.dart';

/// Searches songs by text in each source through the engine, and the
/// artist's most played tracks in the public Deezer catalog.
class MusicSearchService {
  const MusicSearchService(this.engine, {this.http = const BoundedHttp()});
  final MusicEngine engine;
  final BoundedHttp http;
  static const maxPerSource = 8, maxTop = 25;

  bool get available => engine.available;

  Future<List<Candidate>> search(SearchSource source, String query,
      {DownloadCancellation? cancellation}) async {
    final response = await engine.call(
        {'operation': 'search', 'provider': source.provider, 'query': query},
        cancellation: cancellation);
    cancellation?.check();
    final rows = response['candidates'];
    if (rows is! List || rows.length > maxPerSource) {
      throw const FormatException('Resposta de busca inválida.');
    }
    final found = <Candidate>[];
    for (final row in rows) {
      final candidate =
          parseMusicCandidate(Map<String, dynamic>.from(row as Map));
      // Each section only shows its own source.
      if (SearchSource.of(candidate.kind) == source) found.add(candidate);
    }
    return found;
  }

  /// The artist named exactly by [query], with up to 25 most played tracks;
  /// null when the text is not an artist's name.
  Future<ArtistMatch?> artist(String query) async {
    final search = _json(await http.text(Uri.https('api.deezer.com',
        '/search/artist', {'q': query.trim(), 'limit': '1'})));
    final rows = search['data'];
    if (rows is! List || rows.isEmpty || rows.first is! Map) return null;
    final row = Map<String, dynamic>.from(rows.first as Map);
    final id = '${row['id']}';
    final name = row['name'];
    if (!RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(id) ||
        name is! String ||
        !namesArtist(query, name)) {
      return null;
    }
    final top = _json(await http.text(
        Uri.https('api.deezer.com', '/artist/$id/top', {'limit': '$maxTop'})));
    final tracks = top['data'];
    final candidates = <Candidate>[];
    if (tracks is List) {
      for (final track in tracks.take(maxTop)) {
        if (track is Map) {
          final parsed = _track(Map<String, dynamic>.from(track));
          if (parsed != null) candidates.add(parsed);
        }
      }
    }
    final picture = row['picture_medium'];
    final fans = row['nb_fan'];
    return ArtistMatch(
        name: name.trim(),
        pageUrl: 'https://www.deezer.com/artist/$id',
        pictureUrl:
            picture is String && picture.startsWith('https://') ? picture : '',
        fans: fans is int && fans >= 0 ? fans : 0,
        top: candidates);
  }

  static Map<String, dynamic> _json(String body) {
    final data = jsonDecode(body);
    if (data is! Map<String, dynamic> || data.containsKey('error')) {
      throw const FormatException(
          'O catálogo da Deezer está temporariamente indisponível.');
    }
    return data;
  }

  /// A Deezer track of the public catalog, as a full Deezer recording with
  /// its 30 s preview.
  static Candidate? _track(Map<String, dynamic> row) {
    final id = '${row['id']}';
    final title = row['title'], duration = row['duration'];
    if (!RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(id) ||
        title is! String ||
        title.trim().isEmpty ||
        title.length > 400 ||
        duration is! int ||
        duration < 0 ||
        duration > 3600) {
      return null;
    }
    String text(Object? value) =>
        value is String && value.length <= 400 && !value.contains('\n')
            ? value
            : '';
    String https(Object? value) =>
        value is String && value.startsWith('https://') && value.length < 2048
            ? value
            : '';
    final artist = row['artist'], album = row['album'];
    return Candidate(
        title: title.trim(),
        artist: text(artist is Map ? artist['name'] : null),
        album: text(album is Map ? album['title'] : null),
        durationMs: duration * 1000,
        pageUrl: 'https://www.deezer.com/track/$id',
        previewUrl: https(row['preview']),
        coverUrl: https(album is Map ? album['cover_medium'] : null),
        kind: SourceKind.deezerFull,
        recordingType: 'DEEZER_TRACK',
        sourceId: id,
        explicit: row['explicit_lyrics'] is bool
            ? row['explicit_lyrics'] as bool
            : null);
  }
}
