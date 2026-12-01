import '../library/domain/models.dart';
import 'soundcloud_link.dart';

enum MusicLinkKind {
  spotify,
  deezer,
  youtubeMusic,
  youtube,
  soundcloud,
  mp3,
  webAudio
}

class MusicLink {
  const MusicLink(this.kind, this.url, this.id);
  final MusicLinkKind kind;
  final String url, id;

  /// Already analyzed by Capturar áudio, never inferred from a pasted URL.
  static MusicLink captured(String url, String id) {
    final uri = Uri.tryParse(url);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        url.length > 2048 ||
        RegExp(r'[\x00-\x20]').hasMatch(url) ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(id)) {
      throw const FormatException(
          'Fonte de captura inválida. Analise o link novamente.');
    }
    return MusicLink(MusicLinkKind.webAudio, url, id);
  }

  static MusicLink parse(String input) {
    final value = input.trim();
    if (value.length > 4096) throw const FormatException('Link muito longo.');
    if (SoundCloudLink.recognizes(value)) {
      final soundcloud = SoundCloudLink.parse(value);
      if (soundcloud.resource == SoundCloudResource.playlist) {
        throw const FormatException(
            'Use Importar playlist para uma lista SoundCloud.');
      }
      return MusicLink(
          MusicLinkKind.soundcloud, soundcloud.url, soundcloud.url);
    }
    if (RegExp(r'^spotify:track:[A-Za-z0-9]{22}$').hasMatch(value)) {
      return MusicLink(
          MusicLinkKind.spotify,
          'https://open.spotify.com/track/${value.split(':').last}',
          value.split(':').last);
    }
    final uri = Uri.tryParse(value);
    if (uri == null ||
        !['http', 'https'].contains(uri.scheme) ||
        uri.host.isEmpty ||
        uri.userInfo.isNotEmpty ||
        uri.hasFragment ||
        (uri.scheme == 'https' ? uri.port != 443 : uri.port != 80)) {
      throw const FormatException(
          'Use um link HTTP/HTTPS público, sem credenciais.');
    }
    if (uri.host == 'open.spotify.com' && uri.scheme == 'https') {
      final match = RegExp(r'^/(?:intl-[a-z-]+/)?track/([A-Za-z0-9]{22})/?$')
          .firstMatch(uri.path);
      if (match == null) {
        throw const FormatException('Use um link de faixa do Spotify.');
      }
      return MusicLink(MusicLinkKind.spotify,
          'https://open.spotify.com/track/${match[1]}', match[1]!);
    }
    if (['www.deezer.com', 'deezer.com'].contains(uri.host) &&
        uri.scheme == 'https') {
      final match =
          RegExp(r'^/(?:[a-z]{2}(?:-[a-z]{2})?/)?track/([1-9][0-9]{0,18})/?$')
              .firstMatch(uri.path);
      if (match == null) {
        throw const FormatException('Use um link completo de faixa da Deezer.');
      }
      return MusicLink(MusicLinkKind.deezer,
          'https://www.deezer.com/track/${match[1]}', match[1]!);
    }
    if ([
          'music.youtube.com',
          'www.youtube.com',
          'youtube.com',
          'm.youtube.com',
          'youtu.be'
        ].contains(uri.host) &&
        uri.scheme == 'https') {
      final id = uri.host == 'youtu.be' && uri.pathSegments.length == 1
          ? uri.pathSegments.single
          : uri.path == '/watch'
              ? uri.queryParameters['v'] ?? ''
              : '';
      if (!RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id)) {
        throw const FormatException(
            'Use o link de uma faixa ou vídeo do YouTube.');
      }
      final music = uri.host == 'music.youtube.com';
      return MusicLink(
          music ? MusicLinkKind.youtubeMusic : MusicLinkKind.youtube,
          'https://${music ? 'music' : 'www'}.youtube.com/watch?v=$id',
          id);
    }
    if (uri.path.toLowerCase().endsWith('.mp3') &&
        !uri.hasQuery &&
        !['youtube.com', 'www.youtube.com', 'youtu.be', 'music.youtube.com']
            .contains(uri.host)) {
      return MusicLink(MusicLinkKind.mp3, uri.toString(), '');
    }
    throw const FormatException(
        'Use uma faixa do Spotify, SoundCloud, Deezer, YouTube ou MP3 direto sem parâmetros.');
  }

  static MusicLink fromIdentifier(MusicLinkKind kind, String input) {
    final value = input.trim();
    if (value.contains('://') || value.startsWith('spotify:')) {
      return parse(value);
    }
    return parse(switch (kind) {
      MusicLinkKind.spotify => 'https://open.spotify.com/track/$value',
      MusicLinkKind.deezer => 'https://www.deezer.com/track/$value',
      MusicLinkKind.youtubeMusic => 'https://music.youtube.com/watch?v=$value',
      MusicLinkKind.youtube => 'https://www.youtube.com/watch?v=$value',
      MusicLinkKind.soundcloud => 'https://soundcloud.com/$value',
      MusicLinkKind.mp3 => value,
      MusicLinkKind.webAudio => throw const FormatException(
          'Analise o link em Capturar áudio para identificar a gravação.'),
    });
  }

  static List<MusicLink> batch(String input) {
    if (input.length > 32768) {
      throw const FormatException('O lote excede o limite de leitura.');
    }
    final lines = input
        .split(RegExp(r'[\r\n]+'))
        .map((s) => s.trim())
        .where((s) => s.isNotEmpty)
        .toList();
    if (lines.isEmpty || lines.length > 20) {
      throw const FormatException('Adicione de 1 a 20 links por vez.');
    }
    final result = <MusicLink>[];
    for (var i = 0; i < lines.length; i++) {
      try {
        result.add(parse(lines[i]));
      } on FormatException catch (error) {
        throw FormatException('Link ${i + 1}: ${error.message}');
      }
    }
    // Each line is an occurrence, including intentional repetitions.
    return result;
  }
}

class ResolvedMusicLink {
  const ResolvedMusicLink(
      {required this.link,
      required this.draft,
      this.source,
      this.alternatives = const [],
      this.pinned = false,
      this.pendingReason = '',
      this.ready = false});
  final String pendingReason;
  final MusicLink link;
  final TrackDraft draft;
  final Candidate? source;
  final List<Candidate> alternatives;
  final bool pinned, ready;

  ResolvedMusicLink prepared(
          {Candidate? source,
          List<Candidate> alternatives = const [],
          required bool ready}) =>
      ResolvedMusicLink(
          link: link,
          draft: draft,
          source: source ?? this.source,
          alternatives: alternatives,
          pinned: pinned,
          pendingReason: pendingReason,
          ready: ready);

  Track get matchingTrack => Track(
      id: 0,
      collectionId: 0,
      position: 0,
      title: draft.title,
      artist: draft.artist,
      album: draft.album,
      durationMs: draft.durationMs,
      isrc: draft.isrc,
      coverUrl: draft.coverUrl,
      sourceUrl: draft.sourceUrl,
      mediaUrl: '',
      sourceKind: SourceKind.none,
      status: TrackStatus.pending,
      selected: false,
      localPath: '',
      error: '',
      resolvedTitle: '',
      resolvedArtist: '',
      explicit: draft.explicit);
}
