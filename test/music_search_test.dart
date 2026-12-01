import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:definitive_downloader/core/network/bounded_http.dart';
import 'package:definitive_downloader/core/platform/desktop_files.dart';
import 'package:definitive_downloader/core/storage/database.dart';
import 'package:definitive_downloader/features/downloads/download_service.dart';
import 'package:definitive_downloader/features/importing/csv_importer.dart';
import 'package:definitive_downloader/features/importing/music_link.dart';
import 'package:definitive_downloader/features/importing/music_link_catalog.dart';
import 'package:definitive_downloader/features/importing/spotify_importer.dart';
import 'package:definitive_downloader/features/library/application/library_controller.dart';
import 'package:definitive_downloader/features/library/data/library_repository.dart';
import 'package:definitive_downloader/features/library/domain/models.dart';
import 'package:definitive_downloader/features/matching/deezer_catalog.dart';
import 'package:definitive_downloader/features/matching/music_engine.dart';
import 'package:definitive_downloader/features/music_search/application/music_search_controller.dart';
import 'package:definitive_downloader/features/music_search/data/music_search_service.dart';
import 'package:definitive_downloader/features/music_search/domain/music_search.dart';
import 'package:definitive_downloader/features/organization/data/collection_organization_repository.dart';
import 'package:flutter/services.dart';

Map<String, Object> deezerRow(int id, String title,
        {String artist = 'Banda'}) =>
    {
      'kind': 'deezerFull',
      'recordingType': 'DEEZER_TRACK',
      'sourceId': '$id',
      'title': title,
      'artist': artist,
      'album': 'Álbum',
      'durationMs': 200000,
      'pageUrl': 'https://www.deezer.com/track/$id',
      'coverUrl': '',
      'isrc': '',
    };

Map<String, Object> youtubeMusicRow(String id, String title) => {
      'kind': 'youtubeMusic',
      'recordingType': 'MUSIC_VIDEO_TYPE_ATV',
      'title': title,
      'artist': 'Banda',
      'album': '',
      'durationMs': 199000,
      'pageUrl': 'https://music.youtube.com/watch?v=$id',
      'coverUrl': '',
      'isrc': '',
    };

Map<String, Object> soundcloudRow(int id, String title) => {
      'kind': 'soundcloud',
      'recordingType': 'SOUNDCLOUD_TRACK',
      'sourceId': '$id',
      'title': title,
      'artist': 'Banda',
      'album': '',
      'durationMs': 201000,
      'pageUrl': 'https://soundcloud.com/banda/faixa-$id',
      'coverUrl': '',
      'isrc': '',
    };

Map<String, Object> youtubeRow(String id, String title) => {
      'kind': 'youtube',
      'recordingType': 'MUSIC_VIDEO_TYPE_OMV',
      'title': title,
      'artist': 'Banda',
      'album': '',
      'durationMs': 210000,
      'pageUrl': 'https://www.youtube.com/watch?v=$id',
      'coverUrl': '',
      'isrc': '',
    };

/// Answers `search` per provider; providers in [failing] are unavailable.
class SearchEngineFixture implements MusicEngine {
  SearchEngineFixture(this.rows, {this.failing = const {}});
  final Map<String, List<Map<String, Object>>> rows;
  final Set<String> failing;
  final requests = <Map<String, dynamic>>[];
  @override
  bool get available => true;
  @override
  Future<Map<String, dynamic>> call(Map<String, dynamic> request,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress}) async {
    requests.add(request);
    if (request['operation'] != 'search') throw StateError('Operação.');
    final provider = request['provider'] as String;
    if (failing.contains(provider)) {
      throw const FormatException('Fonte fora do ar.');
    }
    return {'candidates': rows[provider] ?? const []};
  }
}

/// The public Deezer catalog for the artist lookup.
class DeezerHttpFixture extends BoundedHttp {
  DeezerHttpFixture({this.artist});
  final String? artist;
  final asked = <Uri>[];
  @override
  Future<String> text(Uri uri) async {
    asked.add(uri);
    if (uri.path == '/search/artist') {
      return jsonEncode({
        'data': [
          if (artist != null)
            {
              'id': 27,
              'name': artist,
              'picture_medium': 'https://e-cdns.example/a.jpg',
              'nb_fan': 123456
            }
        ]
      });
    }
    if (uri.path == '/artist/27/top') {
      return jsonEncode({
        'data': [
          for (var i = 1; i <= 3; i++)
            {
              'id': 900 + i,
              'title': 'Sucesso $i',
              'duration': 180 + i,
              'preview': 'https://cdns-preview.example/$i.mp3',
              'artist': {'name': artist},
              'album': {'title': 'Coletânea', 'cover_medium': ''},
            }
        ]
      });
    }
    return '{"data":[]}';
  }
}

/// Every pasted link resolves to that exact version (manual source).
class SearchLinkCatalog extends MusicLinkCatalog {
  @override
  Future<ResolvedMusicLink> resolve(MusicLink link) async => ResolvedMusicLink(
      link: link,
      ready: true,
      pinned: true,
      draft: TrackDraft(
          title: 'Faixa ${link.id}',
          artist: 'Banda',
          durationMs: 200000,
          sourceUrl: link.url,
          mediaUrl: link.url,
          sourceKind: switch (link.kind) {
            MusicLinkKind.deezer => SourceKind.deezerFull,
            MusicLinkKind.soundcloud => SourceKind.soundcloud,
            MusicLinkKind.youtube => SourceKind.youtube,
            _ => SourceKind.youtubeMusic,
          }));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('domínio', () {
    test('nome do artista, mais próximas primeiro e fonte por tipo', () {
      expect(namesArtist('imagine dragons', 'Imagine Dragons'), isTrue);
      expect(namesArtist('Beyonce', 'Beyoncé'), isTrue);
      expect(
          namesArtist('believer imagine dragons', 'Imagine Dragons'), isFalse);
      Candidate c(String title, String artist) => Candidate(
          title: title,
          artist: artist,
          album: '',
          durationMs: 0,
          pageUrl: 'https://www.deezer.com/track/1',
          previewUrl: '',
          coverUrl: '');
      expect(
          closestFirst('believer dragons', [
            c('Thunder', 'Imagine Dragons'),
            c('Believer', 'Imagine Dragons'),
            c('Believer (Cover)', 'Outra'),
          ]).map((x) => x.title),
          ['Believer', 'Thunder', 'Believer (Cover)']);
      expect(SearchSource.of(SourceKind.soundcloud), SearchSource.soundcloud);
      expect(SearchSource.of(SourceKind.directMp3), isNull);
      expect(searchDuration(201000), '3:21');
    });
  });

  group('serviço', () {
    test('cada seção só mostra a própria fonte; resposta inválida falha',
        () async {
      final engine = SearchEngineFixture({
        'deezerFull': [deezerRow(1, 'A'), youtubeMusicRow('aaaaaaaaaaa', 'B')],
      });
      final service = MusicSearchService(engine, http: DeezerHttpFixture());
      final found = await service.search(SearchSource.deezer, 'a música');
      expect(found.map((c) => c.title), ['A']);
      expect(engine.requests.single, {
        'operation': 'search',
        'provider': 'deezerFull',
        'query': 'a música'
      });
      final tooMany = SearchEngineFixture({
        'soundcloud': [for (var i = 1; i <= 9; i++) soundcloudRow(i, 'x')]
      });
      await expectLater(
          MusicSearchService(tooMany).search(SearchSource.soundcloud, 'x y'),
          throwsFormatException);
    });

    test('artista exato traz as mais tocadas com prévia; outro nome não',
        () async {
      final http = DeezerHttpFixture(artist: 'Imagine Dragons');
      final service = MusicSearchService(SearchEngineFixture({}), http: http);
      final artist = (await service.artist('imagine dragons'))!;
      expect(artist.name, 'Imagine Dragons');
      expect(artist.fans, 123456);
      expect(artist.top.map((c) => c.title),
          ['Sucesso 1', 'Sucesso 2', 'Sucesso 3']);
      expect(artist.top.first.kind, SourceKind.deezerFull);
      expect(artist.top.first.pageUrl, 'https://www.deezer.com/track/901');
      expect(artist.top.first.previewUrl, 'https://cdns-preview.example/1.mp3');
      expect(await service.artist('believer imagine dragons'), isNull);
    });
  });

  group('controlador', () {
    late Directory temp;
    late LibraryController library;
    late SearchEngineFixture engine;
    setUp(() async {
      temp = await Directory.systemTemp.createTemp('dd-search-');
      final repo = LibraryRepository(AppDatabase('${temp.path}/library.db'));
      await repo.database.initialize();
      library = LibraryController(
          repository: repo,
          files: DesktopFiles(),
          spotify: SpotifyImporter(const BoundedHttp()),
          csv: const CsvImporter(),
          catalog: const DeezerCatalog(BoundedHttp()),
          downloader: DownloadService(const BoundedHttp(), rootBundle),
          linkCatalog: SearchLinkCatalog());
      library.outputDirectory = '${temp.path}/Downloads';
      engine = SearchEngineFixture({
        'deezerFull': [deezerRow(11, 'Thunder'), deezerRow(12, 'Believer')],
        'youtubeMusic': [youtubeMusicRow('bbbbbbbbbbb', 'Believer')],
        'youtube': [youtubeRow('ccccccccccc', 'Believer (Official Video)')],
      }, failing: {
        'soundcloud'
      });
    });
    tearDown(() async {
      library.dispose();
      await temp.delete(recursive: true);
    });

    test('pesquisa as fontes, ordena e não altera a biblioteca', () async {
      final search = MusicSearchController(
          MusicSearchService(engine, http: DeezerHttpFixture(artist: 'Banda')),
          library);
      addTearDown(search.dispose);
      await search.search('x');
      expect(search.message, contains('2 a 300'));
      await search.search('believer');
      expect(engine.requests.map((r) => r['provider']).toSet(),
          {'deezerFull', 'youtubeMusic', 'soundcloud', 'youtube'});
      expect(search.results[SearchSource.deezer]!.map((c) => c.title),
          ['Believer', 'Thunder'],
          reason: 'O que contém o texto pesquisado vem primeiro.');
      expect(search.failures.keys, [SearchSource.soundcloud],
          reason: 'Uma fonte fora do ar não esconde as outras.');
      expect(search.artist, isNull, reason: '“believer” não é o artista.');
      expect(search.visible.map((r) => r.source), [
        SearchSource.deezer,
        SearchSource.deezer,
        SearchSource.youtubeMusic,
        SearchSource.youtube,
      ]);
      search.setFilter(SearchSource.youtube);
      expect(
          search.visible.single.candidate.title, 'Believer (Official Video)');
      search.setFilter(null);
      expect(await library.repository.collections(), isEmpty);

      // The artist's name brings the most played tracks first.
      await search.search('banda');
      expect(search.artist!.name, 'Banda');
      expect(search.visible.take(3).every((r) => r.top), isTrue);
      search.selectTop();
      expect(search.chosen.map((r) => r.candidate.title),
          ['Sucesso 1', 'Sucesso 2', 'Sucesso 3']);
    });

    test('adiciona na ordem marcada e cria playlist com local', () async {
      final search = MusicSearchController(
          MusicSearchService(engine, http: DeezerHttpFixture()), library);
      addTearDown(search.dispose);
      await search.search('believer');
      final rows = search.visible;
      // Checked out of the screen order: YouTube Music, then Deezer.
      search.select(rows[2], true);
      search.select(rows[0], true);
      expect(search.chosen.map((r) => r.candidate.pageUrl), [
        'https://music.youtube.com/watch?v=bbbbbbbbbbb',
        'https://www.deezer.com/track/12',
      ]);

      final id =
          await CollectionOrganizationRepository(library.repository.database)
              .create('Minha playlist');
      final playlist = (await library.repository.collectionById(id))!;
      expect(await search.addToPlaylist(playlist), isTrue,
          reason: search.message);
      expect(search.message, '2 músicas adicionadas a “Minha playlist”.');
      expect(search.selected, isEmpty);
      var tracks = (await library.repository.page(id)).items;
      expect(tracks.map((t) => t.mediaUrl), [
        'https://music.youtube.com/watch?v=bbbbbbbbbbb',
        'https://www.deezer.com/track/12',
      ]);

      // A new playlist with its own location, in the order checked.
      search.select(search.visible[1], true);
      search.select(search.visible[3], true);
      final root = '${temp.path}/Outro HD';
      final created = await search.newPlaylist('Believer', root: root);
      expect(created, isNotNull, reason: search.message);
      expect(search.message, 'Playlist “Believer” criada com 2 músicas.');
      tracks = (await library.repository.page(created!.id)).items;
      expect(tracks.map((t) => t.mediaUrl), [
        'https://www.deezer.com/track/11',
        'https://www.youtube.com/watch?v=ccccccccccc',
      ]);
      expect((await library.destinations.describe(created.id)).root, root);
    });
  });
}
