import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:definitive_downloader/core/network/bounded_http.dart';
import 'package:definitive_downloader/features/downloads/download_cancellation.dart';
import 'package:definitive_downloader/features/downloads/transfer_progress.dart';
import 'package:definitive_downloader/features/importing/soundcloud_catalog.dart';
import 'package:definitive_downloader/features/importing/soundcloud_transport.dart';
import 'package:definitive_downloader/features/matching/catalog_search_engine.dart';
import 'package:definitive_downloader/features/matching/deezer_audio.dart';
import 'package:definitive_downloader/features/matching/deezer_download.dart';
import 'package:definitive_downloader/features/matching/music_engine.dart';

List<int> hex(String value) => [
      for (var i = 0; i < value.length; i += 2)
        int.parse(value.substring(i, i + 2), radix: 16)
    ];

/// Striped fixture: every third 2048-byte block encrypted, plus a tail.
Uint8List striped(String id, List<Uint8List> blocks, List<int> tail) {
  final cipher = Blowfish(deezerRecordingKey(id));
  return Uint8List.fromList([
    for (var i = 0; i < blocks.length; i++)
      ...(i % 3 == 0
          ? cipher.encryptCbc(blocks[i], const [0, 1, 2, 3, 4, 5, 6, 7])
          : blocks[i]),
    ...tail
  ]);
}

class FakeEngine implements MusicEngine {
  final requests = <Map<String, dynamic>>[];
  @override
  bool get available => true;
  @override
  Future<Map<String, dynamic>> call(Map<String, dynamic> request,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress}) async {
    requests.add(request);
    return {'engine': true};
  }
}

class FakeHttp implements BoundedHttp {
  FakeHttp(this.answer);
  final Object Function(Uri) answer;
  final calls = <Uri>[];
  @override
  Future<Uint8List> bytes(Uri uri, {int maximumBytes = 2 * 1024 * 1024}) async {
    calls.add(uri);
    return Uint8List.fromList(utf8.encode(jsonEncode(answer(uri))));
  }

  @override
  Future<String> text(Uri uri) async => utf8.decode(await bytes(uri));
}

class SearchSoundCloud implements SoundCloudTransport {
  final calls = <Uri>[];
  @override
  Future<SoundCloudResponse> get(Uri url, {required int maximumBytes}) async {
    calls.add(url);
    if (url.host == 'soundcloud.com') {
      return SoundCloudResponse(
          url, '<script src="https://a-v2.sndcdn.com/assets/app.js"></script>');
    }
    if (url.host == 'a-v2.sndcdn.com') {
      return SoundCloudResponse(url, 'client_id:"${'x' * 32}"');
    }
    Map<String, dynamic> row(int id, {bool public = true}) => {
          'id': id,
          'kind': 'track',
          'title': 'Canção $id',
          'public': public,
          'permalink_url': 'https://soundcloud.com/pessoa/cancao-$id',
          'full_duration': 180000,
          'policy': 'ALLOW',
          'streamable': true,
          'media': {
            'transcodings': [
              {
                'url': 'https://api-v2.soundcloud.com/media/test',
                'format': {'protocol': 'hls'}
              }
            ]
          },
          'artwork_url': 'https://i1.sndcdn.com/cover.jpg',
          'publisher_metadata': {'artist': 'Pessoa'},
        };
    return SoundCloudResponse(
        url,
        jsonEncode({
          'collection': [row(1), row(2, public: false), row(3)]
        }));
  }
}

class FakeDeezerWeb implements DeezerWeb {
  FakeDeezerWeb(this.audio,
      {this.cdnHosts = const ['e-cdns-proxy-1.dzcdn.net'],
      this.length,
      this.hq = true});
  final Uint8List audio;
  final List<String> cdnHosts;
  final int? length;
  final bool hq;
  final accountCalls = <Uri>[];
  final otherCalls = <Uri>[];
  Object? licenseBody;
  var closed = false;
  static const arl = 'a1234567890123456789012345678901234567890123456789'
      '01234567890123456789012345678901';

  @override
  Future<Uint8List> account(Uri uri, String arl,
      {required int maximumBytes}) async {
    expect(arl, FakeDeezerWeb.arl);
    accountCalls.add(uri);
    final body = uri.path.startsWith('/ajax/')
        ? jsonEncode({
            'results': {
              'USER': {
                'USER_ID': 7,
                'OPTIONS': {'license_token': 'lic', 'can_stream_hq': hq}
              }
            }
          })
        : '<script>window.__DZR_APP_STATE__ = {"DATA":{"SNG_ID":"3135556",'
            '"TRACK_TOKEN":"tok","SNG_TITLE":"Faixa {real}","ART_NAME":"Artista",'
            '"ALB_TITLE":"Álbum"}};window.other = {};</script>';
    return Uint8List.fromList(utf8.encode(body));
  }

  @override
  Future<Uint8List> license(Uri uri, Object body) async {
    otherCalls.add(uri);
    licenseBody = body;
    return Uint8List.fromList(utf8.encode(jsonEncode({
      'data': [
        {
          'media': [
            {
              'sources': [
                {'url': 'https://${cdnHosts.first}/media/1/x'}
              ]
            }
          ]
        }
      ]
    })));
  }

  var _hop = 0;
  @override
  Future<DeezerStream> cdn(Uri uri) async {
    otherCalls.add(uri);
    _hop++;
    if (_hop < cdnHosts.length) {
      return DeezerStream(302, const Stream.empty(),
          location: 'https://${cdnHosts[_hop]}/media/2/x');
    }
    return DeezerStream(
        200,
        Stream.fromIterable([
          for (var i = 0; i < audio.length; i += 5000)
            audio.sublist(i, i + 5000 > audio.length ? audio.length : i + 5000)
        ]),
        length: length ?? audio.length);
  }

  @override
  void close() => closed = true;
}

void main() {
  group('blocos Deezer em Dart', () {
    test('vetor conhecido do Blowfish e vetores do motor Python', () {
      expect(
          Blowfish(List.filled(8, 0))
              .decryptCbc(hex('4ef997456198dd78'), List.filled(8, 0)),
          List.filled(8, 0));
      // Generated by runtime/music_worker (recording_key + pycryptodome).
      expect(
          deezerRecordingKey('123'), hex('6c32636d67367064637d716c3d3b6363'));
      expect(deezerRecordingKey('3135556'),
          hex('6c6c666b39662c37652575603c643439'));
      expect(
          Blowfish(deezerRecordingKey('123')).decryptCbc(
              hex('21cf11360a9f23a8e2cd57f9fee2a304'
                  '704968515000523524df6fe7949f81c7'),
              const [0, 1, 2, 3, 4, 5, 6, 7]),
          List.generate(32, (i) => i));
      expect(() => deezerRecordingKey('0123'), throwsFormatException);
    });

    test('decodifica igual qualquer que seja o tamanho dos pedaços da rede',
        () {
      final blocks = [
        for (var i = 0; i < 7; i++) Uint8List.fromList(List.filled(2048, i))
      ];
      final encoded = striped('123', blocks, utf8.encode('tail'));
      final expected = [...blocks.expand((b) => b), ...utf8.encode('tail')];
      for (final size in [137, 2048, 65536]) {
        final decoder = DeezerBlocks('123');
        final output = <int>[];
        for (var i = 0; i < encoded.length; i += size) {
          decoder
              .add(encoded.sublist(
                  i, i + size > encoded.length ? encoded.length : i + size))
              .forEach(output.addAll);
        }
        output.addAll(decoder.close());
        expect(output, expected, reason: 'pedaços de $size bytes');
      }
    });
  });

  group('download Deezer em Dart', () {
    late Directory directory;
    setUp(() async {
      directory = await Directory.systemTemp.createTemp('dd-deezer-dart-');
    });
    tearDown(() => directory.delete(recursive: true));
    final candidate = {
      'kind': 'deezerFull',
      'title': 'Solicitada',
      'artist': 'Artista',
      'durationMs': 180000,
      'pageUrl': 'https://www.deezer.com/track/3135556',
      'coverUrl': 'https://e-cdns-images.dzcdn.net/c.jpg',
    };
    final blocks = [
      for (var i = 0; i < 5; i++) Uint8List.fromList(List.filled(2048, 9 + i))
    ];

    test('cookie só na Deezer, licença/CDN sem conta e recebido decodificado',
        () async {
      final web = FakeDeezerWeb(striped('3135556', blocks, [1, 2, 3]),
          cdnHosts: ['e-cdns-proxy-1.dzcdn.net', 'cdnt-proxy-2.dzcdn.net']);
      final progress = <TransferProgress>[];
      final actual = await DeezerDirectDownload(() async => web).receive(
          candidate, FakeDeezerWeb.arl, directory,
          onProgress: progress.add);
      expect(web.accountCalls.every((u) => u.host == 'www.deezer.com'), isTrue);
      expect(web.accountCalls.map((u) => u.path),
          ['/ajax/gw-light.php', '/us/track/3135556']);
      expect(web.otherCalls.map((u) => u.host), [
        'media.deezer.com',
        'e-cdns-proxy-1.dzcdn.net',
        'cdnt-proxy-2.dzcdn.net'
      ]);
      expect(jsonEncode(web.licenseBody), contains('"MP3_320"'));
      expect(jsonEncode(web.licenseBody), isNot(contains(FakeDeezerWeb.arl)));
      expect(web.closed, isTrue);
      expect(actual['title'], 'Faixa {real}');
      expect(actual['album'], 'Álbum');
      expect(actual['pageUrl'], candidate['pageUrl']);
      final file = File('${directory.path}/received.mp3');
      expect(await file.readAsBytes(), [...blocks.expand((b) => b), 1, 2, 3]);
      expect(progress.last.received, 5 * 2048 + 3);
    });

    test('conta sem alta qualidade pede MP3_128', () async {
      final web = FakeDeezerWeb(striped('3135556', blocks, []), hq: false);
      await DeezerDirectDownload(() async => web)
          .receive(candidate, FakeDeezerWeb.arl, directory);
      expect(jsonEncode(web.licenseBody), contains('"MP3_128"'));
    });

    test('recusa CDN alheio, arquivo incompleto, pasta ocupada e link inválido',
        () async {
      Future<void> refused(FakeDeezerWeb web,
          {Map<String, dynamic>? input, String arl = FakeDeezerWeb.arl}) async {
        final work = await directory.createTemp('case-');
        await expectLater(
            DeezerDirectDownload(() async => web)
                .receive(input ?? candidate, arl, work),
            throwsFormatException);
      }

      final audio = striped('3135556', blocks, []);
      await refused(FakeDeezerWeb(audio,
          cdnHosts: ['e-cdns-proxy-1.dzcdn.net', 'dzcdn.net.example.com']));
      await refused(FakeDeezerWeb(audio, length: audio.length + 10));
      await refused(FakeDeezerWeb(audio), input: {
        ...candidate,
        'pageUrl': 'https://www.deezer.com/track/1?x=1'
      });
      await refused(FakeDeezerWeb(audio), arl: 'curta');
      final busy = await directory.createTemp('busy-');
      await File('${busy.path}/outro.mp3').writeAsString('x');
      await expectLater(
          DeezerDirectDownload(() async => FakeDeezerWeb(audio))
              .receive(candidate, FakeDeezerWeb.arl, busy),
          throwsFormatException);
    });

    test('estado da página: um objeto JSON, chaves em textos, nada executado',
        () {
      expect(
          DeezerDirectDownload.trackState(
              'x window.__DZR_APP_STATE__={"DATA":{"A":"}\\"{"}}\nfoo()')['A'],
          '}"{');
      for (final html in [
        '<p>sem estado</p>',
        'window.__DZR_APP_STATE__ = run({"DATA":{}})',
        'window.__DZR_APP_STATE__ = {"DATA":{"A":1}',
        'window.__DZR_APP_STATE__ = {"OUTRO":{}}',
      ]) {
        expect(
            () => DeezerDirectDownload.trackState(html), throwsFormatException,
            reason: html);
      }
    });

    test('motor só confere e marca o arquivo, sem sessão da conta', () async {
      final engine = FakeEngine();
      final web = FakeDeezerWeb(striped('3135556', blocks, []));
      final result = await CatalogSearchEngine(engine,
          deezerDownload: DeezerDirectDownload(() async => web)).call({
        'operation': 'download',
        'candidate': candidate,
        'arl': FakeDeezerWeb.arl,
        'outputTitle': 'Meu nome',
        'directory': directory.absolute.path,
      });
      expect(result, {'engine': true});
      final finish = engine.requests.single;
      expect(finish['operation'], 'finishAudio');
      expect(finish['expectedMs'], 180000);
      expect(finish['outputTitle'], 'Meu nome');
      expect((finish['candidate'] as Map)['title'], 'Faixa {real}');
      expect(jsonEncode(finish), isNot(contains(FakeDeezerWeb.arl)));
      expect(
          sha256.convert(
              await File('${directory.path}/received.mp3').readAsBytes()),
          sha256.convert(blocks.expand((b) => b).toList()));
    });
  });

  group('buscas em Dart', () {
    test('Deezer por ISRC exato e depois pela busca, no formato do motor',
        () async {
      final http = FakeHttp((uri) => uri.path == '/track/isrc:GBAYE0000351'
          ? {
              'error': {'code': 800}
            }
          : {
              'data': [
                {
                  'id': 3135556,
                  'title': 'Yellow',
                  'duration': 266,
                  'artist': {'name': 'Coldplay'},
                  'album': {
                    'title': 'Parachutes',
                    'cover_big': 'https://c/x.jpg'
                  },
                  'isrc': 'GBAYE0000351',
                  'explicit_lyrics': false,
                },
                {'id': 'abc'},
              ]
            });
      final engine = FakeEngine();
      final result = await CatalogSearchEngine(engine, http: http).call({
        'operation': 'search',
        'provider': 'deezerFull',
        'query': 'Coldplay Yellow',
        'isrc': 'GBAYE0000351',
      });
      expect(engine.requests, isEmpty);
      final rows = result['candidates'] as List;
      expect(rows, hasLength(1));
      expect(rows.single['pageUrl'], 'https://www.deezer.com/track/3135556');
      expect(rows.single['durationMs'], 266000);
      expect(rows.single['recordingType'], 'DEEZER_TRACK');
      expect(http.calls.map((u) => u.path),
          ['/track/isrc:GBAYE0000351', '/search']);
    });

    test('SoundCloud pela API pública, sem faixas privadas; resto vai ao motor',
        () async {
      final transport = SearchSoundCloud();
      final engine = FakeEngine();
      final search = CatalogSearchEngine(engine,
          soundcloud: SoundCloudCatalog(transport: transport),
          dartSoundCloud: true);
      final result = await search.call(
          {'operation': 'search', 'provider': 'soundcloud', 'query': 'canção'});
      final rows = result['candidates'] as List;
      expect(rows.map((r) => r['sourceId']), ['1', '3']);
      expect(rows.first['artist'], 'Pessoa');
      expect(transport.calls.last.path, '/search/tracks');
      expect(transport.calls.last.queryParameters['limit'], '8');
      await search.call(
          {'operation': 'search', 'provider': 'soundcloud', 'query': 'outra'});
      // The client ID is reused, not read again for each search.
      expect(
          transport.calls.where((u) => u.host == 'a-v2.sndcdn.com').length, 1);
      await search.call(
          {'operation': 'search', 'provider': 'youtubeMusic', 'query': 'x y'});
      expect(engine.requests.single['provider'], 'youtubeMusic');
      await expectLater(
          search.call(
              {'operation': 'search', 'provider': 'soundcloud', 'query': 'x'}),
          throwsFormatException);
      // Android keeps the engine for SoundCloud.
      final android = FakeEngine();
      await CatalogSearchEngine(android, dartSoundCloud: false).call(
          {'operation': 'search', 'provider': 'soundcloud', 'query': 'canção'});
      expect(android.requests.single['provider'], 'soundcloud');
    });
  });
}
