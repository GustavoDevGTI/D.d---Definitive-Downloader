import '../../connections/application/music_account_access.dart';
import '../../connections/domain/music_account.dart';
import '../../downloads/download_cancellation.dart';
import '../../importing/collection_link_composer.dart';
import '../../importing/deezer_playlist_catalog.dart';
import '../../importing/managed_spotify_playlists.dart';
import '../../importing/music_link.dart';
import '../../importing/music_link_catalog.dart';
import '../../importing/music_link_service.dart';
import '../../importing/playlist_catalog.dart';
import '../../importing/playlist_transcription.dart';
import '../../importing/public_playlist_link.dart';
import '../../importing/soundcloud_catalog.dart';
import '../../importing/soundcloud_link.dart';
import '../../importing/spotify_importer.dart';
import '../../importing/trackhop_client.dart';
import '../../importing/youtube_playlist_catalog.dart';
import '../../matching/music_resolver.dart';
import '../domain/models.dart';

/// Provider selection and account policy for imports, independent of UI state
/// and of writing a playlist to the library.
class LibraryImportSources {
  const LibraryImportSources(
      {required this.spotify,
      required this.soundcloud,
      required this.deezer,
      required this.youtube,
      required this.music,
      required this.isDisposed,
      this.trackhop,
      this.managedSpotify,
      this.accounts,
      this.linkCatalog});
  final SpotifyImporter spotify;
  final SoundCloudCatalog soundcloud;
  final DeezerPlaylistCatalog deezer;
  final YouTubePlaylistCatalog youtube;
  final MusicResolver? music;
  final bool Function() isDisposed;
  final TrackhopClient? Function()? trackhop;
  final ManagedSpotifyPlaylists? managedSpotify;
  final MusicAccountAccess? accounts;
  final MusicLinkCatalog? linkCatalog;

  MusicLinkCatalog get tracks =>
      linkCatalog ??
      MusicLinkCatalog(spotify: trackhop?.call(), soundcloud: soundcloud);

  Future<bool> authorize(String input, {bool playlists = false}) async {
    final requiringAccounts = <String>[];
    var needsTrackhop = false;
    for (final raw in input.split(RegExp(r'[\r\n]+'))) {
      final ref = raw.trim();
      if ((managedSpotify != null || playlists) &&
          SpotifyImporter.recognizesPlaylist(ref)) {
        spotify.playlistId(ref);
        needsTrackhop = managedSpotify == null;
      } else if (playlists && _isDeezerPlaylist(ref)) {
        continue;
      } else {
        requiringAccounts.add(ref);
      }
    }
    final access = accounts;
    return access == null ||
        ((!needsTrackhop || await access.connect(MusicAccount.spotify)) &&
            await access.ensure(requiringAccounts.join('\n')));
  }

  bool _isDeezerPlaylist(String input) {
    final uri = Uri.tryParse(input);
    return const {'deezer.com', 'www.deezer.com'}.contains(uri?.host) &&
        uri!.pathSegments.contains('playlist');
  }

  Future<bool> authorizePrimary() async =>
      accounts == null || await accounts!.connect(MusicAccount.deezer);

  Future<bool> _offerDeezer() async {
    final decision = await accounts!.offerDeezerForPlaylist();
    if (isDisposed() || decision == MusicAccountDecision.cancelled) {
      throw const DownloadCancelled();
    }
    return decision == MusicAccountDecision.connected;
  }

  PlaylistCatalog _playlists({bool importingLinks = false}) => PlaylistCatalog(
      spotify: spotify,
      trackhop: trackhop?.call(),
      managedSpotify: managedSpotify,
      soundcloud: soundcloud,
      deezer: deezer,
      youtube: youtube,
      available: music?.available == true,
      deezerConnected: music?.connection.connected == true,
      offerDeezer: importingLinks && accounts != null ? _offerDeezer : null);

  CollectionLinkComposer get _composer => CollectionLinkComposer(
      _playlists(importingLinks: true), MusicLinkService(tracks, music));

  Future<ImportedCollection> read(String url,
          {bool importingLinks = false,
          bool Function()? cancelled,
          void Function(int, int)? onProgress}) =>
      _playlists(importingLinks: importingLinks)
          .read(url, cancelled: cancelled, onProgress: onProgress);

  Future<List<ResolvedMusicLink>> compose(String input,
          {required int capacity,
          required DownloadCancellation cancellation,
          bool prepare = true,
          void Function(String)? onProgress}) =>
      _composer.resolve(input,
          capacity: capacity,
          cancellation: cancellation,
          prepare: prepare,
          onProgress: onProgress);

  Future<ResolvedMusicLink> prepareLink(
          ResolvedMusicLink entry, DownloadCancellation token) =>
      MusicLinkService(tracks, music).prepare(entry, cancellation: token);

  Future<List<ResolvedMusicLink>> resolve(String input) =>
      MusicLinkService(tracks, music).resolve(input);

  Future<PlaylistTranscription> transcribe(
      String input, DownloadCancellation cancellation) async {
    final url = input.trim();
    if (url.length > 4096 || url.isEmpty) {
      throw const FormatException('Cole um link de playlist válido.');
    }
    if (PublicPlaylistLink.recognize(url) == null &&
        !SoundCloudLink.recognizes(url)) {
      spotify.playlistId(url);
      if (managedSpotify == null &&
          accounts != null &&
          !await accounts!.connect(MusicAccount.spotify)) {
        throw const FormatException('Conexão Spotify cancelada.');
      }
    }
    cancellation.check();
    final collection = await read(url, cancelled: () => cancellation.cancelled);
    return PlaylistTranscription.read(collection, cancellation);
  }
}
