import '../../library/domain/models.dart';
import '../../library/domain/track_listing.dart' show foldTrackText;

/// Where Músicas → Pesquisar looks for songs.
enum SearchSource {
  deezer('Deezer', 'deezerFull'),
  youtubeMusic('YouTube Music', 'youtubeMusic'),
  soundcloud('SoundCloud', 'soundcloud'),
  youtube('YouTube (vídeos)', 'youtube');

  const SearchSource(this.label, this.provider);
  final String label;

  /// Engine provider name for the `search` operation.
  final String provider;

  static SearchSource? of(SourceKind kind) => switch (kind) {
        SourceKind.deezerFull => SearchSource.deezer,
        SourceKind.youtubeMusic => SearchSource.youtubeMusic,
        SourceKind.soundcloud => SearchSource.soundcloud,
        SourceKind.youtube => SearchSource.youtube,
        _ => null,
      };
}

/// One song found by the search; [id] keeps it apart from the same link in
/// another section (an artist's top tracks and the Deezer results).
class SearchResult {
  const SearchResult(this.candidate, this.source, {this.top = false});
  final Candidate candidate;
  final SearchSource source;

  /// From the artist's most played tracks, not from the text search.
  final bool top;
  String get id => '${top ? 'top' : source.name}:${candidate.pageUrl}';
}

/// The artist whose name is exactly what was typed, with most played tracks.
class ArtistMatch {
  const ArtistMatch(
      {required this.name,
      required this.pageUrl,
      required this.pictureUrl,
      required this.fans,
      required this.top});
  final String name, pageUrl, pictureUrl;
  final int fans;
  final List<Candidate> top;
}

String _folded(String value) => foldTrackText(value)
    .replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), ' ')
    .trim();

/// The typed text is the artist's name (accents, case and punctuation aside).
bool namesArtist(String query, String artist) {
  final typed = _folded(query), name = _folded(artist);
  return typed.isNotEmpty && typed == name;
}

/// Results whose title and artist contain every typed word come first, in
/// the order the source gave them; the others follow.
List<Candidate> closestFirst(String query, List<Candidate> found) {
  final words = _folded(query).split(' ').where((w) => w.isNotEmpty).toSet();
  if (words.isEmpty) return found;
  bool close(Candidate c) {
    final text = '${_folded(c.title)} ${_folded(c.artist)}'.split(' ').toSet();
    return words.every(text.contains);
  }

  return [...found.where(close), ...found.where((c) => !close(c))];
}

String searchDuration(int milliseconds) {
  if (milliseconds <= 0) return '';
  final seconds = milliseconds ~/ 1000;
  return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
}
