import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:definitive_downloader/app/theme.dart';
import 'package:definitive_downloader/features/media_capture/application/media_downloads_controller.dart';
import 'package:definitive_downloader/features/media_capture/data/media_previews.dart';
import 'package:definitive_downloader/features/media_capture/domain/media_capture.dart';
import 'package:definitive_downloader/features/media_capture/presentation/media_capture_panel.dart';
import 'package:definitive_downloader/features/media_capture/presentation/media_collections_workspace.dart';
import 'package:definitive_downloader/features/media_capture/presentation/media_downloads_workspace.dart';
import 'media_capture_test.dart';
import 'widget_io.dart';

/// No network in widget tests: every preview shows the media icon.
class _NoPreviews extends MediaPreviews {
  @override
  Future<Uint8List?> load(String url, {String pageUrl = ''}) async => null;
}

void main() {
  for (final width in [320.0, 1360.0]) {
    testWidgets('captura de mídias e Downloads coloridos em ${width.toInt()}px',
        (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Directory temp;
      late MediaDownloadsController downloads;
      await tester.runAsync(() async {
        temp = await Directory.systemTemp.createTemp('dd-media-ui-');
        (downloads, _, _) = await mediaFixture(temp, {
          'https://p.org/galeria': {
            'title': 'Galeria com um título bem comprido para testar o corte',
            'items': [
              mediaRow(1),
              mediaRow(2, kind: 'video', via: 'extractor'),
              mediaRow(3, title: 'Foto com um nome longo demais para a linha'),
            ],
          },
        });
      });
      var openedDownloads = false;
      try {
        await tester.pumpWidget(MaterialApp(
            theme: appTheme(),
            home: Scaffold(
                body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: MediaCapturePanel(
                        downloads: downloads,
                        previews: _NoPreviews(),
                        pickFolder: () async => null,
                        displayPath: (path) => path,
                        onDownloads: () => openedDownloads = true)))));
        expect(
            find.byKey(const ValueKey('link-grabber-start')), findsOneWidget);
        await tester.enterText(find.byKey(const ValueKey('capture-url-media')),
            'https://p.org/galeria');
        await tester.runAsync(() =>
            tester.tap(find.byKey(const ValueKey('capture-analyze-media'))));
        final first = find.byKey(ValueKey('captured-media-${mediaId(1)}'));
        await ioUntil(tester, () => first.evaluate().isNotEmpty);
        await tester.pumpAndSettle();
        expect(find.text('3 de 3 selecionadas'), findsOneWidget);
        expect(find.text('Só fotos'), findsOneWidget);
        expect(find.byKey(const ValueKey('destination-path')), findsOneWidget);
        expect(
            find.byKey(const ValueKey('media-new-playlist')), findsOneWidget);
        expect(tester.takeException(), isNull);
        // Only the checkbox changes the selection.
        await tester.ensureVisible(first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Foto 1'));
        await tester.pumpAndSettle();
        expect(find.text('3 de 3 selecionadas'), findsOneWidget);

        // Resolution from 4K to 144p; each row shows what it gives.
        expect(
            tester
                .widget<Text>(find
                    .byKey(ValueKey('captured-media-details-${mediaId(1)}')))
                .data,
            startsWith('Foto · 480p'));
        await tester
            .ensureVisible(find.byKey(const ValueKey('media-resolution')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('media-resolution')));
        await tester.pumpAndSettle();
        for (final label in ['4K', '1440p', '1080p', '720p', '480p', '240p']) {
          expect(find.text(label), findsWidgets, reason: label);
        }
        await tester.tap(find.text('360p').last);
        await tester.pumpAndSettle();
        expect(
            tester
                .widget<Text>(find
                    .byKey(ValueKey('captured-media-details-${mediaId(1)}')))
                .data,
            startsWith('Foto · 480p → 360p'));
        expect(tester.takeException(), isNull);

        await tester
            .ensureVisible(find.byKey(const ValueKey('media-new-playlist')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('media-new-playlist')));
        await tester.pumpAndSettle();
        await tester.enterText(
            find.byKey(const ValueKey('media-playlist-name')), 'Viagem');
        await tester.pump();
        await tester.runAsync(() =>
            tester.tap(find.byKey(const ValueKey('media-playlist-create'))));
        await ioUntil(tester, () => openedDownloads);
        // The queue started from the dialog runs in the test's time.
        await ioUntil(
            tester, () => !downloads.running && downloads.active == 0);
        await tester.runAsync(downloads.reload);
        expect(downloads.items, hasLength(3));
        expect(downloads.items.map((item) => item.status),
            everyElement(MediaDownloadStatus.completed),
            reason: downloads.items.map((item) => item.error).join(' | '));
        expect(downloads.playlists.single.name, 'Viagem');

        await tester.pumpWidget(MaterialApp(
            theme: appTheme(),
            home: Scaffold(
                body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: MediaDownloadsWorkspace(
                        controller: downloads,
                        openFolder: (_) async {},
                        displayPath: (path) => path)))));
        await tester.pump(const Duration(milliseconds: 300));
        await tester.pump(const Duration(milliseconds: 300));
        final row =
            find.byKey(ValueKey('media-download-${downloads.items.first.id}'));
        expect(row, findsOneWidget);
        final decoration =
            tester.widget<Container>(row).decoration as BoxDecoration;
        expect(decoration.border, isA<Border>());
        expect((decoration.border! as Border).left.color,
            Color(0xFF000000 | downloads.playlists.single.color),
            reason: 'Mídia em playlist recebe a cor dela.');
        expect(find.textContaining('Concluído'), findsNWidgets(3));
        expect(find.text('3 mídias'), findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        downloads.dispose();
        await tester.runAsync(() => deleteTemp(temp));
      }
    });
  }

  for (final width in [320.0, 1360.0]) {
    testWidgets('coleções de mídias em ${width.toInt()}px', (tester) async {
      tester.view.physicalSize = Size(width, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Directory temp;
      late MediaDownloadsController downloads;
      late MediaPlaylist trip;
      await tester.runAsync(() async {
        temp = await Directory.systemTemp.createTemp('dd-media-ui-');
        final (controller, _, root) = await mediaFixture(temp, {});
        downloads = controller;
        trip = await downloads.createPlaylist(
            'Viagem com um nome bem comprido para a linha estreita', root.path);
        await downloads.createPlaylist('Outra', root.path);
        await downloads.repository.enqueue([
          for (final n in [1, 2])
            MediaDraft(
                capturedMedia(mediaRow(n, kind: n == 2 ? 'video' : 'image'),
                    pageUrl: 'https://p.org/', pageTitle: 'P'),
                trip.folder,
                playlistId: trip.id)
        ]);
        await downloads.reload();
      });
      var captured = 0;
      try {
        await tester.pumpWidget(MaterialApp(
            theme: appTheme(),
            home: Scaffold(
                body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: MediaCollectionsWorkspace(
                        controller: downloads,
                        pickFolder: () async => null,
                        openFolder: (_) async {},
                        openFile: (_) async {},
                        displayPath: (path) => path,
                        onCapture: () => captured++)))));
        await tester.pump(const Duration(milliseconds: 300));
        expect(find.text('Playlists de mídias'), findsOneWidget);
        final open = find.byKey(ValueKey('media-collection-open-${trip.id}'));
        expect(open, findsOneWidget);
        expect(
            find.textContaining('2 mídias · 1 foto · 1 vídeo'), findsOneWidget);
        expect(tester.takeException(), isNull);

        await tester.tap(open);
        await ioUntil(
            tester,
            () =>
                find
                    .byKey(const ValueKey('media-collection-title'))
                    .evaluate()
                    .isNotEmpty &&
                find.textContaining('Foto 1').evaluate().isNotEmpty);
        expect(find.textContaining('Vídeo 2'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Selection only by the checkbox; then move one item to another list.
        await tester.tap(find.byWidgetPredicate((widget) =>
            widget is Checkbox && widget.semanticLabel == 'Selecionar Foto 1'));
        await tester.pump();
        expect(find.text('1 de 2 selecionadas'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('media-collection-move')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('media-move-none')), findsOneWidget);
        await tester.runAsync(() => tester.tap(find.text('Outra')));
        await ioUntil(
            tester, () => find.textContaining('Foto 1').evaluate().isEmpty);
        expect(find.textContaining('mídia movida'), findsOneWidget);
        await tester.tap(find.text('OK').last);
        await tester.pumpAndSettle();

        await tester
            .tap(find.byKey(const ValueKey('media-collection-capture')));
        await tester.pump();
        expect(captured, 1);
        expect(downloads.captureTarget?.id, trip.id);

        await tester.tap(find.byKey(const ValueKey('media-collection-back')));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('media-collection-create')),
            findsOneWidget);
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        downloads.dispose();
        await tester.runAsync(() => deleteTemp(temp));
      }
    });
  }
}
