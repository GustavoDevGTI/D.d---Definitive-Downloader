import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:definitive_downloader/core/storage/database.dart';
import 'package:definitive_downloader/features/audio_capture/data/capture_sessions.dart';
import 'package:definitive_downloader/features/matching/android_music_engine.dart';
import 'package:definitive_downloader/features/media_capture/application/link_grabber.dart';
import 'package:definitive_downloader/features/media_capture/application/media_capture_controller.dart';
import 'package:definitive_downloader/features/media_capture/application/media_downloads_controller.dart';
import 'package:definitive_downloader/features/media_capture/data/clipboard_reader.dart';
import 'package:definitive_downloader/features/media_capture/data/link_notice.dart';
import 'package:definitive_downloader/features/media_capture/data/media_capture_service.dart';
import 'package:definitive_downloader/features/media_capture/data/media_repository.dart';
import 'package:definitive_downloader/features/media_capture/domain/media_capture.dart';
import 'support/media_fixture.dart';

/// A real PNG drawn by Flutter, so the engine's FFmpeg can read and reduce it.
Future<Uint8List> _png(int width, int height) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(Rect.fromLTWH(0, 0, width.toDouble(), height.toDouble()),
      Paint()..color = const Color(0xFF287DAB));
  canvas.drawCircle(Offset(width / 2, height / 2), height / 4,
      Paint()..color = const Color(0xFFC9345B));
  final image = await recorder.endRecording().toImage(width, height);
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  return data!.buffer.asUint8List();
}

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets(
      'Android analisa página, reduz resolução, organiza coleção e capta links',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final temp =
        await (await getTemporaryDirectory()).createTemp('dd-native-media-');
    final wide = await _png(1920, 1080);
    final tall = await _png(1080, 1920);
    final video = base64Decode(mediaFixtureMp4.replaceAll(RegExp(r'\s'), ''));
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final response = request.response;
      switch (request.uri.path) {
        case '/galeria':
          response.headers.contentType = ContentType.html;
          response.write('<html><head><title>Galeria nativa</title>'
              '<meta property="og:image" content="/paisagem.png"></head><body>'
              '<img src="/paisagem.png" alt="Paisagem do teste">'
              '<img src="/retrato.png" alt="Retrato do teste">'
              '<video controls src="/clip.mp4"></video></body></html>');
        case '/paisagem.png' || '/retrato.png':
          final bytes = request.uri.path == '/paisagem.png' ? wide : tall;
          response.headers.contentType = ContentType('image', 'png');
          response.contentLength = bytes.length;
          response.add(bytes);
        case '/clip.mp4':
          response.headers.contentType = ContentType('video', 'mp4');
          response.contentLength = video.length;
          response.add(video);
        default:
          response.statusCode = 404;
      }
      await response.close();
    });
    final engine = await AndroidMusicEngine.installed();
    expect(engine.available, isTrue, reason: engine.initializationError);
    final database = AppDatabase(p.join(temp.path, 'library.db'));
    await database.initialize();
    final root = p.join(temp.path, 'media');
    final downloads = MediaDownloadsController(
        repository: MediaRepository(database),
        service: MediaCaptureService(engine),
        sessions: MemoryCaptureSessionStore(),
        defaultRoot: () async => root,
        canChooseFolder: false);
    final capture = MediaCaptureController(downloads);
    try {
      await downloads.load();
      expect(downloads.root, root);

      // Analysis: the extractor and the page HTML on the device.
      await capture.analyze('http://127.0.0.1:${server.port}/galeria');
      expect(capture.message, isEmpty);
      final found = capture.items;
      for (final item in found) {
        debugPrint('DD_ANDROID_MEDIA_FOUND ${item.kind.name} ${item.via.name} '
            '${item.title} ${item.width}x${item.height} '
            '${mediaResolutionLabel(item.width, item.height)} '
            'q=${item.qualities.map((q) => q.height).join(',')}');
      }
      expect(found.where((item) => item.kind == MediaKind.image).length, 2);
      expect(found.where((item) => item.kind == MediaKind.video).length, 1);

      // Download everything into a new playlist, limited to 480p.
      capture.setMaxHeight(480);
      expect(await capture.downloadToNewPlaylist('Android'), isTrue,
          reason: capture.message);
      for (var i = 0;
          i < 1800 && (downloads.running || downloads.active > 0);
          i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      await downloads.reload();
      final playlist = downloads.playlists.single;
      expect(playlist.folder, p.join(root, 'Android'));
      expect(downloads.items, hasLength(3));
      for (final item in downloads.items) {
        debugPrint('DD_ANDROID_MEDIA_SAVED ${item.kind.name} ${item.via.name} '
            '${item.status.name} ${item.width}x${item.height} '
            '${mediaResolutionLabel(item.width, item.height)} '
            '${item.bytes} ${p.basename(item.localPath)} '
            'note="${item.note}" error="${item.error}"');
        expect(item.status, MediaDownloadStatus.completed, reason: item.error);
        expect(item.maxHeight, 480);
        expect(p.dirname(item.localPath), playlist.folder);
        expect(await File(item.localPath).exists(), isTrue);
        // Photos and the 720p-only video all come out at 480p on Android.
        expect(item.note, isEmpty);
        expect(item.width < item.height ? item.width : item.height, 480);
      }
      expect(
          downloads.items
              .where((item) => item.kind == MediaKind.video)
              .single
              .localPath,
          endsWith('.mp4'));

      // Collections on the device: move out of the playlist and delete it.
      final first = downloads.items.first;
      expect(await downloads.assign([first.id], null), 1);
      await downloads.deletePlaylist(playlist);
      expect(downloads.playlists, isEmpty);
      expect(downloads.looseCount, 3);
      expect(await File(first.localPath).exists(), isTrue);

      // Link capture: the copy time comes from Android, then the text.
      const reader = ClipboardReader();
      final before = await reader.stamp();
      final links = <Uri>[];
      final grabber = LinkGrabber(links.addAll,
          reader: reader, interval: const Duration(hours: 1));
      await grabber.start();
      await Clipboard.setData(
          const ClipboardData(text: 'veja https://example.org/dd-android'));
      final after = await reader.stamp();
      debugPrint('DD_ANDROID_MEDIA_CLIP $before -> $after');
      expect(after, isNotNull);
      expect(after, isNot(before));
      await grabber.check();
      grabber.stop();
      expect(links.map((uri) => uri.toString()),
          ['https://example.org/dd-android']);

      // The chime plays through the native channel; the app shows the notice.
      await const MethodChannel('br.com.definitivedownloader/files')
          .invokeMethod<void>('playLinkNotice');
      expect(await const LinkNotice().received('Link recebido', 'example.org'),
          isFalse);
      debugPrint('DD_ANDROID_MEDIA_OK');
    } finally {
      capture.dispose();
      downloads.dispose();
      await server.close(force: true);
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
