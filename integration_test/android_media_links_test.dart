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
import 'package:definitive_downloader/features/media_capture/application/media_capture_controller.dart';
import 'package:definitive_downloader/features/media_capture/application/media_downloads_controller.dart';
import 'package:definitive_downloader/features/media_capture/data/media_capture_service.dart';
import 'package:definitive_downloader/features/media_capture/data/media_repository.dart';
import 'package:definitive_downloader/features/media_capture/data/shared_media_links.dart';

/// The runner script answers the markers: it shares a text with
/// "Capturar mídias (D.d)" through `am start`, then opens the notification
/// shade and taps "Capturar link copiado", as a person would.
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android recebe links compartilhados e do botão da notificação',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final temp =
        await (await getTemporaryDirectory()).createTemp('dd-native-links-');
    final recorder = ui.PictureRecorder();
    Canvas(recorder).drawRect(
        const Rect.fromLTWH(0, 0, 320, 240), Paint()..color = Colors.teal);
    final image = await recorder.endRecording().toImage(320, 240);
    final png = (await image.toByteData(format: ui.ImageByteFormat.png))!
        .buffer
        .asUint8List();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final response = request.response;
      final path = request.uri.path;
      if (path.endsWith('.png')) {
        response.headers.contentType = ContentType('image', 'png');
        response.contentLength = png.length;
        response.add(png);
      } else if (['/a', '/b', '/c', '/d'].contains(path)) {
        response.headers.contentType = ContentType.html;
        response.write('<html><head><title>Página $path</title></head>'
            '<body><img src="$path.png" alt="Foto da página $path"></body></html>');
      } else {
        response.statusCode = 404;
      }
      await response.close();
    });
    final base = 'http://127.0.0.1:${server.port}';
    final engine = await AndroidMusicEngine.installed();
    expect(engine.available, isTrue, reason: engine.initializationError);
    final database = AppDatabase(p.join(temp.path, 'library.db'));
    await database.initialize();
    final downloads = MediaDownloadsController(
        repository: MediaRepository(database),
        service: MediaCaptureService(engine),
        sessions: MemoryCaptureSessionStore(),
        defaultRoot: () async => p.join(temp.path, 'media'),
        canChooseFolder: false);
    final shared = SharedMediaLinks();
    await shared.take(); // Leftovers of earlier runs are not part of this test.
    final capture = MediaCaptureController(downloads,
        shared: shared, interval: const Duration(hours: 1));
    List<String> grabbed() =>
        capture.grabbed.map((link) => link.url.toString()).toList();
    Future<void> waitFor(bool Function() done, String what) async {
      for (var i = 0; i < 1200 && !done(); i++) {
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
      expect(done(), isTrue, reason: '$what: ${grabbed()}');
    }

    try {
      await downloads.load();
      await capture.startGrabbing();
      expect(capture.captureNotification, isTrue,
          reason: 'Notificações permitidas ao pacote de teste.');
      expect(await shared.notificationShown(), isTrue);

      // Share with "Capturar mídias (D.d)": two links in one text.
      debugPrint('DD_ANDROID_LINKS_SHARE $base');
      await waitFor(() => grabbed().length == 2, 'Compartilhamento');
      expect(grabbed(), ['$base/a', '$base/b']);

      // Copy several links at once, then the notification button.
      await Clipboard.setData(
          ClipboardData(text: 'veja $base/c\ne também $base/d'));
      debugPrint('DD_ANDROID_LINKS_CLIP');
      await waitFor(() => grabbed().length == 4, 'Botão da notificação');
      expect(grabbed(), ['$base/a', '$base/b', '$base/c', '$base/d']);

      await waitFor(
          () => capture.grabbed
              .every((link) => link.state == GrabbedLinkState.done),
          'Análises');
      expect(
          capture.grabbed.map((link) => link.detail), everyElement('1 mídia'));
      expect(capture.items, hasLength(4));

      capture.stopGrabbing();
      await Future<void>.delayed(const Duration(milliseconds: 500));
      expect(await shared.notificationShown(), isFalse);
      debugPrint('DD_ANDROID_LINKS_OK');
    } finally {
      capture.dispose();
      shared.dispose();
      downloads.dispose();
      await server.close(force: true);
      await temp.delete(recursive: true);
    }
  }, timeout: const Timeout(Duration(minutes: 8)));
}
