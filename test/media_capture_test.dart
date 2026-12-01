import 'dart:async';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:definitive_downloader/core/storage/database.dart';
import 'package:definitive_downloader/features/audio_capture/data/capture_sessions.dart';
import 'package:definitive_downloader/features/downloads/download_cancellation.dart';
import 'package:definitive_downloader/features/downloads/transfer_progress.dart';
import 'package:definitive_downloader/features/matching/music_engine.dart';
import 'package:definitive_downloader/features/media_capture/application/link_grabber.dart';
import 'package:definitive_downloader/features/media_capture/application/media_capture_controller.dart';
import 'package:definitive_downloader/features/media_capture/application/media_downloads_controller.dart';
import 'package:definitive_downloader/features/media_capture/data/clipboard_reader.dart';
import 'package:definitive_downloader/features/media_capture/data/link_notice.dart';
import 'package:definitive_downloader/features/media_capture/data/shared_media_links.dart';
import 'package:definitive_downloader/features/media_capture/data/media_capture_service.dart';
import 'package:definitive_downloader/features/media_capture/data/media_repository.dart';
import 'package:definitive_downloader/features/media_capture/domain/media_capture.dart';

String mediaId(int n) => n.toRadixString(16).padLeft(64, 'a');

Map<String, Object> mediaRow(int n,
        {String kind = 'image', String via = 'direct', String? title}) =>
    {
      'id': mediaId(n),
      'kind': kind,
      'via': via,
      'url': 'https://cdn.example.org/m$n.${kind == 'image' ? 'jpg' : 'mp4'}',
      'title': title ?? (kind == 'image' ? 'Foto $n' : 'Vídeo $n'),
      'thumb': '',
      'w': 800,
      'h': 600,
      'ms': kind == 'video' ? 4000 : 0,
      'ext': kind == 'image' ? 'jpg' : 'mp4',
      if (via == 'extractor') 'entry': 'v$n',
    };

/// Answers analyses from [pages] and writes a small file for downloads.
class MediaFixtureEngine implements MusicEngine {
  MediaFixtureEngine(this.pages);
  final Map<String, Map<String, Object>> pages;
  final requests = <Map<String, dynamic>>[];
  Completer<void>? hold;
  @override
  bool get available => true;
  @override
  Future<Map<String, dynamic>> call(Map<String, dynamic> request,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress}) async {
    requests.add(request);
    if (request['operation'] == 'mediaAnalyze') {
      final page = pages[request['url']];
      if (page == null) {
        throw const FormatException(
            'Nenhuma foto ou vídeo foi encontrado nesta página.');
      }
      return {'pageUrl': request['url'], ...page};
    }
    if (request['operation'] != 'mediaDownload') {
      throw StateError('Operação inesperada.');
    }
    await hold?.future;
    cancellation?.check();
    final item = request['item'] as Map;
    final extension = item['kind'] == 'image' ? 'jpg' : 'mp4';
    final path = p.join(request['directory'] as String, 'media.$extension');
    await File(path).writeAsBytes(List.filled(2048, 7));
    onProgress?.call(const TransferProgress(received: 2048, total: 2048));
    // A chosen limit comes back as the real resolution of the file.
    final limit = request['maxHeight'] as int? ?? 0;
    return {
      'path': path,
      'bytes': 2048,
      'extension': extension,
      if (limit > 0) ...{
        'width': (limit * 16 / 9).round(),
        'height': limit,
        'note': ''
      },
    };
  }
}

class _Shared extends SharedMediaLinks {
  final pending = <String>[];
  final notifications = <bool>[];
  bool allowed = true;
  void send(String text) {
    pending.add(text);
    notifyListeners();
  }

  @override
  Future<List<String>> take() async {
    final taken = [...pending];
    pending.clear();
    return taken;
  }

  @override
  Future<bool> notification(bool enabled) async {
    notifications.add(enabled);
    return enabled && allowed;
  }
}

class _Notice extends LinkNotice {
  _Notice(this.shown);
  final bool shown;
  final calls = <String>[];
  @override
  Future<bool> received(String title, String body) async {
    calls.add('$title|$body');
    return shown;
  }
}

class _Reader implements ClipboardReader {
  String? value;
  int? stampValue;
  int reads = 0;
  @override
  Future<int?> stamp() async => stampValue;
  @override
  Future<String?> text() async {
    reads++;
    return value;
  }
}

Future<(MediaDownloadsController, MediaFixtureEngine, Directory)> mediaFixture(
    Directory temp, Map<String, Map<String, Object>> pages) async {
  final database = AppDatabase(p.join(temp.path, 'library.db'));
  await database.initialize();
  final engine = MediaFixtureEngine(pages);
  final root = Directory(p.join(temp.path, 'Downloads'));
  await root.create();
  final downloads = MediaDownloadsController(
      repository: MediaRepository(database),
      service: MediaCaptureService(engine),
      sessions: MemoryCaptureSessionStore(),
      defaultRoot: () async => root.path);
  await downloads.load();
  return (downloads, engine, root);
}

Future<void> idle(MediaDownloadsController downloads) async {
  for (var i = 0;
      i < 1500 && (downloads.running || downloads.active > 0);
      i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  await downloads.reload();
}

Future<void> deleteTemp(Directory temp) async {
  for (var i = 0; i < 10; i++) {
    try {
      await temp.delete(recursive: true);
      return;
    } on FileSystemException {
      await Future<void>.delayed(const Duration(milliseconds: 200));
    }
  }
}

void main() {
  group('domínio', () {
    test('links copiados: ordem, pontuação, repetidos e inválidos', () {
      expect(
          linksIn('veja https://a.org/x). e http://b.org/y, '
                  'https://a.org/x ftp://c.org https://user:pw@d.org/')
              .map((uri) => uri.toString()),
          ['https://a.org/x', 'http://b.org/y']);
      expect(linksIn('sem link aqui'), isEmpty);
      expect(
          linksIn(List.generate(70, (i) => 'https://e.org/$i').join(' '))
              .length,
          50);
    });

    test('mídia do motor é validada', () {
      CapturedMedia parse(Map<String, Object> row) =>
          capturedMedia(row, pageUrl: 'https://p.org/', pageTitle: 'P');
      final photo = parse(mediaRow(1));
      expect(photo.kind, MediaKind.image);
      expect(photo.preview, photo.url);
      final video = parse(mediaRow(2, kind: 'video', via: 'extractor'));
      expect(video.toEngine(), containsPair('entry', 'v2'));
      for (final wrong in [
        {...mediaRow(3), 'id': 'curto'},
        {...mediaRow(3), 'kind': 'audio'},
        {...mediaRow(3), 'via': 'extractor'},
        {...mediaRow(3), 'url': 'file:///c:/x.jpg'},
        {...mediaRow(3), 'thumb': 'http://inseguro.org/t.jpg'},
        {...mediaRow(3), 'title': ''},
        {...mediaRow(3), 'w': -1},
      ]) {
        expect(() => parse(wrong), throwsFormatException, reason: '$wrong');
      }
    });

    test('cor da playlist não repete enquanto houver cor livre', () {
      final first = mediaPlaylistColor({});
      final second = mediaPlaylistColor({first});
      expect(second, isNot(first));
      final palette = <int>{};
      for (var i = 0; i < 14; i++) {
        palette.add(mediaPlaylistColor(palette));
      }
      expect(palette, hasLength(14));
    });
  });

  test('analisa, baixa sem playlist em pasta da página e numera repetidas',
      () async {
    final temp = await Directory.systemTemp.createTemp('dd-media-');
    final (downloads, engine, root) = await mediaFixture(temp, {
      'https://p.org/galeria': {
        'title': 'Galeria de viagem',
        'items': [mediaRow(1), mediaRow(2, title: 'Foto 1'), mediaRow(3)],
      },
      'https://p.org/unica': {
        'title': 'Página única',
        'items': [mediaRow(4, kind: 'video', via: 'extractor')],
      },
    });
    final capture = MediaCaptureController(downloads);
    try {
      // A folder with the page name already exists: never mix files.
      await Directory(p.join(root.path, 'Galeria de viagem')).create();
      await capture.analyze('https://p.org/galeria');
      expect(capture.items, hasLength(3));
      expect(capture.selected, hasLength(3));
      expect(
          capture.destinationPreview, p.join(root.path, 'Galeria de viagem'));
      capture.select(mediaId(3), false);
      expect(await capture.download(), isTrue);
      expect(capture.items.map((item) => item.id), [mediaId(3)]);
      await idle(downloads);
      final folder = p.join(root.path, 'Galeria de viagem (2)');
      expect(downloads.items.map((item) => item.status),
          everyElement(MediaDownloadStatus.completed));
      expect(downloads.items.map((item) => p.basename(item.localPath)).toSet(),
          {'Foto 1.jpg', 'Foto 1 (2).jpg'});
      expect(downloads.items.map((item) => item.folder).toSet(), {folder});
      expect(downloads.items.every((item) => item.playlistId == null), isTrue);
      final history = await downloads.repository.database.run((db) => db
          .select(
              "SELECT name FROM download_history WHERE category='media' ORDER BY name")
          .map((row) => row['name'])
          .toList());
      expect(history, ['Foto 1 (2).jpg', 'Foto 1.jpg']);

      // One media alone gets a folder with its own name.
      capture.clear();
      await capture.analyze('https://p.org/unica');
      expect(capture.destinationPreview, p.join(root.path, 'Vídeo 4'));
      expect(await capture.download(), isTrue);
      await idle(downloads);
      final video = downloads.items.first;
      expect(video.localPath, p.join(root.path, 'Vídeo 4', 'Vídeo 4.mp4'));
      final sent = engine.requests
          .lastWhere((request) => request['operation'] == 'mediaDownload');
      expect(sent['item'], containsPair('entry', 'v4'));
      expect(sent['pageUrl'], 'https://p.org/unica');
    } finally {
      capture.dispose();
      downloads.dispose();
      await deleteTemp(temp);
    }
  });

  test('playlist de mídias tem cor, pasta própria e recebe mais itens',
      () async {
    final temp = await Directory.systemTemp.createTemp('dd-media-');
    final (downloads, _, root) = await mediaFixture(temp, {
      'https://p.org/a': {
        'title': 'A',
        'items': [mediaRow(1), mediaRow(2)],
      },
      'https://p.org/b': {
        'title': 'B',
        'items': [mediaRow(3)],
      },
    });
    final capture = MediaCaptureController(downloads);
    try {
      final other = Directory(p.join(temp.path, 'Outra'));
      await capture.analyze('https://p.org/a');
      capture.useFolderForThisCapture(other.path);
      expect(await capture.downloadToNewPlaylist('Férias'), isTrue);
      await idle(downloads);
      final playlist = downloads.playlists.single;
      expect(playlist.folder, p.join(other.path, 'Férias'));
      expect(downloads.items.map((item) => item.playlistColor).toSet(),
          {playlist.color});
      expect(
          downloads.items.map((item) => item.playlistName).toSet(), {'Férias'});

      // A later page goes to the same playlist folder.
      await capture.analyze('https://p.org/b');
      expect(await capture.downloadToPlaylist(playlist), isTrue);
      await idle(downloads);
      expect(downloads.items.first.folder, playlist.folder);
      expect(await File(downloads.items.first.localPath).exists(), isTrue);

      // A second playlist gets another color.
      final second = await downloads.createPlaylist('Outra lista', root.path);
      expect(second.color, isNot(playlist.color));
    } finally {
      capture.dispose();
      downloads.dispose();
      await deleteTemp(temp);
    }
  });

  test('parar, tentar de novo, remover registro e recuperar interrupção',
      () async {
    final temp = await Directory.systemTemp.createTemp('dd-media-');
    final (downloads, engine, _) = await mediaFixture(temp, {
      'https://p.org/a': {
        'title': 'A',
        'items': [mediaRow(1), mediaRow(2)],
      },
    });
    final capture = MediaCaptureController(downloads);
    try {
      engine.hold = Completer<void>();
      await capture.analyze('https://p.org/a');
      await capture.download();
      for (var i = 0; i < 100 && downloads.currentId == null; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      await downloads.stop();
      engine.hold!.complete();
      await idle(downloads);
      expect(downloads.items.map((item) => item.status),
          everyElement(MediaDownloadStatus.stopped));

      engine.hold = null;
      await downloads.resume();
      await idle(downloads);
      expect(downloads.items.map((item) => item.status),
          everyElement(MediaDownloadStatus.completed));

      final kept = downloads.items.first;
      await downloads.remove([kept.id]);
      expect(downloads.items.map((item) => item.id), isNot(contains(kept.id)));
      expect(await File(kept.localPath).exists(), isTrue,
          reason: 'Remover da lista não apaga o arquivo.');

      // A download running when the app closed can be restarted.
      await downloads.repository.database.run((db) => db.execute(
          "UPDATE media_downloads SET status='downloading' WHERE id=?",
          [downloads.items.first.id]));
      final reopened = MediaDownloadsController(
          repository: downloads.repository,
          service: null,
          sessions: MemoryCaptureSessionStore(),
          defaultRoot: () async => temp.path);
      await reopened.load();
      expect(reopened.items.first.status, MediaDownloadStatus.stopped);
      reopened.dispose();
    } finally {
      capture.dispose();
      downloads.dispose();
      await deleteTemp(temp);
    }
  });

  test('captura de links lê só cópias novas e analisa uma por vez', () async {
    final temp = await Directory.systemTemp.createTemp('dd-media-');
    final (downloads, engine, _) = await mediaFixture(temp, {
      'https://p.org/a': {
        'title': 'A',
        'items': [mediaRow(1)],
      },
      'https://p.org/b': {
        'title': 'B',
        'items': [mediaRow(2), mediaRow(1)],
      },
    });
    final reader = _Reader()..value = 'https://p.org/ja-copiado';
    final capture = MediaCaptureController(downloads,
        clipboard: reader, interval: const Duration(hours: 1));
    try {
      await capture.startGrabbing();
      expect(capture.grabbing, isTrue);
      expect(capture.grabbed, isEmpty,
          reason: 'O que já estava copiado não é capturado.');
      reader.value = 'https://p.org/a e https://p.org/b';
      await capture.grabber.check();
      for (var i = 0;
          i < 200 &&
              capture.grabbed.any((link) =>
                  link.state == GrabbedLinkState.waiting ||
                  link.state == GrabbedLinkState.analyzing);
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
      expect(capture.grabbed.map((link) => link.state),
          everyElement(GrabbedLinkState.done));
      expect(
          capture.grabbed.map((link) => link.detail), ['1 mídia', '1 mídia']);
      expect(capture.items.map((item) => item.id), [mediaId(1), mediaId(2)],
          reason: 'A mesma mídia em duas páginas aparece uma vez.');
      // The same copy again adds nothing.
      await capture.grabber.check();
      expect(capture.grabbed, hasLength(2));
      expect(
          engine.requests
              .where((request) => request['operation'] == 'mediaAnalyze')
              .length,
          2);
      capture.stopGrabbing();
      expect(capture.grabbing, isFalse);

      // Android: an unchanged copy time skips reading the clip.
      final android = _Reader()
        ..stampValue = 5
        ..value = 'https://p.org/a';
      final found = <Uri>[];
      final grabber = LinkGrabber(found.addAll,
          reader: android, interval: const Duration(hours: 1));
      await grabber.start();
      final reads = android.reads;
      await grabber.check();
      expect(android.reads, reads);
      android
        ..stampValue = 6
        ..value = 'https://p.org/novo';
      await grabber.check();
      expect(found.map((uri) => uri.toString()), ['https://p.org/novo']);
      // In the background Android hides the clipboard; coming back with the
      // same copy is not a new link.
      android
        ..stampValue = 0
        ..value = null;
      await grabber.check();
      android
        ..stampValue = 6
        ..value = 'https://p.org/novo';
      await grabber.check();
      expect(found, hasLength(1));
      android
        ..stampValue = 9
        ..value = 'https://p.org/depois';
      await grabber.check();
      expect(found.map((uri) => uri.toString()),
          ['https://p.org/novo', 'https://p.org/depois']);
      grabber.stop();
    } finally {
      capture.dispose();
      downloads.dispose();
      await deleteTemp(temp);
    }
  });

  group('resolução', () {
    test('rótulos 4K, 1080p, 720p… e planos do download', () {
      expect(mediaLimits, [2160, 1440, 1080, 720, 480, 360, 240, 144]);
      expect(mediaResolutionLabel(3840, 2160), '4K');
      expect(mediaResolutionLabel(2560, 1440), '1440p');
      expect(mediaResolutionLabel(1920, 1080), '1080p');
      expect(mediaResolutionLabel(1080, 1920), '1080p');
      expect(mediaResolutionLabel(1920, 800), '1080p');
      expect(mediaResolutionLabel(1280, 720), '720p');
      expect(mediaResolutionLabel(854, 480), '480p');
      expect(mediaResolutionLabel(640, 360), '360p');
      expect(mediaResolutionLabel(426, 240), '240p');
      expect(mediaResolutionLabel(256, 144), '144p');
      expect(mediaResolutionLabel(0, 0), '');
      expect(mediaLimitLabel(0), 'Original');

      CapturedMedia parse(Map<String, Object> row) =>
          capturedMedia(row, pageUrl: 'https://p.org/', pageTitle: 'P');
      final video = parse({
        ...mediaRow(1, kind: 'video', via: 'extractor'),
        'w': 0,
        'h': 0,
        'q': [
          [2160, 900000],
          [1080, 300000],
          [720, 100000],
          [144, 0],
        ],
      });
      expect(video.resolution, 2160);
      expect((video.plan(0).height, video.plan(0).bytes), (2160, 900000));
      expect((video.plan(1080).height, video.plan(1080).bytes), (1080, 300000));
      expect(video.plan(480).height, 144,
          reason: 'A maior resolução oferecida até o limite.');
      expect(video.plan(480).reduced, isFalse);
      // A photo or direct video is converted only when bigger than the limit.
      final photo = parse(mediaRow(2));
      expect(photo.resolution, 480);
      expect(photo.plan(720).reduced, isFalse);
      expect((photo.plan(360).height, photo.plan(360).reduced), (360, true));

      for (final wrong in [
        [
          [1000, 1]
        ],
        [
          [720, -1]
        ],
        [
          [720]
        ],
        List.generate(10, (_) => [720, 1]),
        'muitas',
      ]) {
        expect(
            () => parse(
                {...mediaRow(3, kind: 'video', via: 'extractor'), 'q': wrong}),
            throwsFormatException,
            reason: '$wrong');
      }
    });
  });

  test('resolução escolhida vai ao motor e a real fica registrada', () async {
    final temp = await Directory.systemTemp.createTemp('dd-media-');
    final (downloads, engine, _) = await mediaFixture(temp, {
      'https://p.org/v': {
        'title': 'V',
        'items': [mediaRow(1, kind: 'video', via: 'extractor')],
      },
    });
    final capture = MediaCaptureController(downloads, notice: _Notice(true));
    try {
      await capture.analyze('https://p.org/v');
      capture.setMaxHeight(1000);
      expect(capture.maxHeight, 0, reason: 'Só os limites oferecidos.');
      capture.setMaxHeight(720);
      expect(await capture.download(), isTrue);
      await idle(downloads);
      final request = engine.requests
          .lastWhere((request) => request['operation'] == 'mediaDownload');
      expect(request['maxHeight'], 720);
      final item = downloads.items.single;
      expect(item.status, MediaDownloadStatus.completed);
      expect(item.maxHeight, 720);
      expect((item.width, item.height), (1280, 720));
      expect(mediaResolutionLabel(item.width, item.height), '720p');
    } finally {
      capture.dispose();
      downloads.dispose();
      await deleteTemp(temp);
    }
  });

  test('coleções: criar, editar, pasta de destino, mover, tirar e excluir',
      () async {
    final temp = await Directory.systemTemp.createTemp('dd-media-');
    final (downloads, _, root) = await mediaFixture(temp, {
      'https://p.org/a': {
        'title': 'A',
        'items': [mediaRow(1), mediaRow(2)],
      },
    });
    final capture = MediaCaptureController(downloads, notice: _Notice(true));
    try {
      final trip =
          await downloads.createPlaylist('Viagem', root.path, color: 0x123456);
      expect(
          (trip.color, trip.folder), (0x123456, p.join(root.path, 'Viagem')));
      await expectLater(
          downloads.createPlaylist('Outra', root.path, color: 0x123456),
          throwsFormatException);
      final other = await downloads.createPlaylist('Outra', root.path);

      // One saved file and one item still waiting in the playlist.
      await capture.analyze('https://p.org/a');
      capture.select(mediaId(2), false);
      expect(await capture.downloadToPlaylist(trip), isTrue);
      await idle(downloads);
      final saved = downloads.items.single;
      expect(await File(saved.localPath).exists(), isTrue);
      await downloads.repository.enqueue(
          [MediaDraft(capture.items.single, trip.folder, playlistId: trip.id)]);
      await downloads.reload();
      final waiting = downloads.items
          .firstWhere((item) => item.status == MediaDownloadStatus.queued);

      await downloads.editPlaylist(
          downloads.playlists.firstWhere((list) => list.id == trip.id),
          'Viagem 2026',
          0x654321);
      var current =
          downloads.playlists.firstWhere((list) => list.id == trip.id);
      expect((
        current.name,
        current.color,
        current.folder
      ), (
        'Viagem 2026',
        0x654321,
        trip.folder
      ), reason: 'Renomear não muda a pasta.');
      expect((current.count, current.completed, current.photos, current.active),
          (2, 1, 2, 1));
      await expectLater(
          downloads.editPlaylist(current, 'Viagem 2026', other.color),
          throwsFormatException);

      final elsewhere = Directory(p.join(temp.path, 'HD'));
      final folder =
          await downloads.movePlaylistFolder(current, elsewhere.path);
      expect(folder, p.join(elsewhere.path, 'Viagem 2026'));
      final items = {for (final item in downloads.items) item.id: item};
      expect(items[waiting.id]!.folder, folder,
          reason: 'O que ainda não baixou segue a nova pasta.');
      expect(items[saved.id]!.localPath, saved.localPath);
      expect(await File(saved.localPath).exists(), isTrue,
          reason: 'Arquivos salvos ficam onde estão.');

      expect(await downloads.assign([saved.id], null), 1);
      expect(downloads.looseCount, 1);
      expect(await downloads.assign([waiting.id], other), 1);
      expect(downloads.items.firstWhere((item) => item.id == waiting.id).folder,
          other.folder);
      final listed = await downloads.itemsOf(other.id);
      expect(listed.map((item) => item.id), [waiting.id]);

      downloads.captureInto(
          downloads.playlists.firstWhere((list) => list.id == other.id));
      await downloads.deletePlaylist(other);
      expect(downloads.captureTarget, isNull);
      expect(downloads.playlists.map((list) => list.id), [trip.id]);
      expect(downloads.looseCount, 2,
          reason: 'As mídias da playlist excluída ficam sem playlist.');
      expect(await File(saved.localPath).exists(), isTrue);
      current = downloads.playlists.single;
      expect(current.count, 0);
    } finally {
      capture.dispose();
      downloads.dispose();
      await deleteTemp(temp);
    }
  });

  test('link copiado: aviso do sistema ou do próprio app, um por cópia',
      () async {
    final temp = await Directory.systemTemp.createTemp('dd-media-');
    final (downloads, _, _) = await mediaFixture(temp, {
      'https://p.org/a': {
        'title': 'A',
        'items': [mediaRow(1)],
      },
      'https://p.org/b': {
        'title': 'B',
        'items': [mediaRow(2)],
      },
      'https://p.org/c': {
        'title': 'C',
        'items': [mediaRow(3)],
      },
    });
    Future<void> settle(MediaCaptureController capture) async {
      for (var i = 0;
          i < 200 &&
              capture.grabbed.any((link) =>
                  link.state == GrabbedLinkState.waiting ||
                  link.state == GrabbedLinkState.analyzing);
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    final system = _Notice(true);
    final reader = _Reader();
    final capture = MediaCaptureController(downloads,
        clipboard: reader, notice: system, interval: const Duration(hours: 1));
    final own = _Notice(false);
    final appReader = _Reader();
    final fallback = MediaCaptureController(downloads,
        clipboard: appReader, notice: own, interval: const Duration(hours: 1));
    try {
      await capture.startGrabbing();
      reader.value = 'https://p.org/a';
      await capture.grabber.check();
      reader.value = 'https://p.org/b https://p.org/c';
      await capture.grabber.check();
      await settle(capture);
      expect(system.calls, hasLength(2), reason: 'Um aviso por cópia.');
      expect(system.calls.first, startsWith('Link recebido|p.org/a'));
      expect(system.calls.last, startsWith('2 links recebidos|p.org/c'));
      expect(capture.noticeRevision, 0,
          reason: 'O sistema mostrou; o app não repete.');
      expect(capture.grabbed.map((link) => link.state),
          everyElement(GrabbedLinkState.done),
          reason: 'Cópias em sequência entram na fila e são analisadas.');

      await fallback.startGrabbing();
      appReader.value = 'https://p.org/x';
      await fallback.grabber.check();
      await Future<void>.delayed(Duration.zero);
      expect(fallback.noticeRevision, 1);
      expect(fallback.noticeTitle, 'Link recebido');
      appReader.value = 'https://p.org/y';
      await fallback.grabber.check();
      await Future<void>.delayed(Duration.zero);
      expect(fallback.noticeRevision, 2, reason: 'O próximo substitui.');
      expect(fallback.noticeBody, startsWith('p.org/y'));
      await settle(fallback);
    } finally {
      capture.dispose();
      fallback.dispose();
      downloads.dispose();
      await deleteTemp(temp);
    }
  });

  test(
      'Android: links compartilhados ou do botão da notificação entram na fila',
      () async {
    final temp = await Directory.systemTemp.createTemp('dd-media-');
    final (downloads, engine, _) = await mediaFixture(temp, {
      for (final name in ['a', 'b', 'c', 'd'])
        'https://p.org/$name': {
          'title': name.toUpperCase(),
          'items': [mediaRow(name.codeUnitAt(0))],
        },
    });
    final shared = _Shared()..pending.add('fechado: https://p.org/a');
    final notice = _Notice(true);
    final capture = MediaCaptureController(downloads,
        shared: shared,
        notice: notice,
        clipboard: _Reader(),
        interval: const Duration(hours: 1));
    Future<void> settle() async {
      // Taking shared links from Android is asynchronous.
      await Future<void>.delayed(const Duration(milliseconds: 20));
      for (var i = 0;
          i < 300 &&
              capture.grabbed.any((link) =>
                  link.state == GrabbedLinkState.waiting ||
                  link.state == GrabbedLinkState.analyzing);
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    }

    try {
      // A link shared while the app was closed is taken when it opens.
      await settle();
      expect(capture.grabbed.map((link) => link.url.toString()),
          ['https://p.org/a']);

      await capture.startGrabbing();
      expect(shared.notifications, [true]);
      expect(capture.captureNotification, isTrue);

      // Several links in one share or copy enter in order, one analysis at a time.
      shared.send('https://p.org/b\nhttps://p.org/c e https://p.org/d');
      await settle();
      expect(capture.grabbed.map((link) => link.url.toString()), [
        'https://p.org/a',
        'https://p.org/b',
        'https://p.org/c',
        'https://p.org/d',
      ]);
      expect(capture.grabbed.map((link) => link.state),
          everyElement(GrabbedLinkState.done));
      expect(notice.calls, isEmpty,
          reason: 'O Android já confirmou com aviso e som.');
      expect(
          engine.requests
              .where((request) => request['operation'] == 'mediaAnalyze')
              .map((request) => request['url']),
          [
            'https://p.org/a',
            'https://p.org/b',
            'https://p.org/c',
            'https://p.org/d'
          ]);

      capture.stopGrabbing();
      expect(shared.notifications, [true, false]);
      expect(capture.captureNotification, isFalse);

      // Without notification permission the share target still works.
      shared.allowed = false;
      await capture.startGrabbing();
      expect(capture.captureNotification, isFalse);
      capture.stopGrabbing();
    } finally {
      capture.dispose();
      shared.dispose();
      downloads.dispose();
      await deleteTemp(temp);
    }
  });
}
