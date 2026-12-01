import 'package:definitive_downloader/features/library/domain/track_listing.dart';
import 'widget_io.dart';
import 'package:definitive_downloader/features/library/presentation/track_inspector.dart';
import 'package:definitive_downloader/features/organization/data/collection_organization_repository.dart';
import 'package:definitive_downloader/features/workspace/presentation/workspace_components.dart';
import 'dart:io';
import 'package:flutter/gestures.dart';
import 'dart:ui' as ui;
import 'package:definitive_downloader/features/workspace/presentation/download_table.dart';
import 'package:definitive_downloader/features/workspace/domain/download_columns.dart';
import 'package:definitive_downloader/features/workspace/domain/workspace_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:definitive_downloader/app/definitive_downloader_app.dart';
import 'package:definitive_downloader/core/network/bounded_http.dart';
import 'package:definitive_downloader/core/platform/desktop_files.dart';
import 'package:definitive_downloader/core/storage/database.dart';
import 'package:definitive_downloader/features/downloads/download_service.dart';
import 'package:definitive_downloader/features/importing/csv_importer.dart';
import 'package:definitive_downloader/features/importing/spotify_importer.dart';
import 'package:definitive_downloader/features/library/application/library_controller.dart';
import 'package:definitive_downloader/features/library/data/library_repository.dart';
import 'package:definitive_downloader/features/matching/deezer_catalog.dart';
import 'package:definitive_downloader/features/connections/application/trackhop_connection.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'music_resolver_test.dart' show EmptyEngine, EmptySession;
import 'package:definitive_downloader/features/connections/application/deezer_connection_controller.dart';
import 'package:definitive_downloader/features/matching/music_resolver.dart';
import 'package:definitive_downloader/features/library/domain/models.dart';
import 'package:definitive_downloader/features/library/presentation/sidebar.dart';
import 'package:definitive_downloader/features/workspace/presentation/download_workspace.dart';
import 'package:definitive_downloader/features/workspace/presentation/home_workspace.dart';

Future<void> fixtureEditingLock(AppDatabase database, int id, bool locked) =>
    database.run((db) => db.execute(
        'UPDATE collections SET editing_locked=? WHERE id=?',
        [locked ? 1 : 0, id]));
Future<void> fixtureTrackStatus(AppDatabase database, int id, String status) =>
    database.run((db) =>
        db.execute('UPDATE tracks SET status=? WHERE id=?', [status, id]));
Future<void> fixtureDownloadMembership(AppDatabase database, int id) =>
    database.run((db) => db.execute(
        'UPDATE tracks SET queue_added=1 WHERE collection_id=?', [id]));

void main() {
  Future<void> capture(WidgetTester tester, GlobalKey key, String name) async {
    final output = Platform.environment['DD_LAYOUT_OUTPUT'];
    if (output == null) return;
    await tester.runAsync(() async {
      final boundary =
          key.currentContext!.findRenderObject() as RenderRepaintBoundary;
      final image = await boundary.toImage();
      try {
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        await Directory(output).create(recursive: true);
        await File('$output/$name.png')
            .writeAsBytes(bytes!.buffer.asUint8List());
      } finally {
        image.dispose();
      }
    });
  }

  for (final size in [
    const Size(1920, 1080),
    const Size(1360, 820),
    const Size(900, 820),
    const Size(900, 600),
    const Size(390, 820),
    const Size(320, 820)
  ]) {
    final width = size.width;
    testWidgets(
        'lista e ações acessíveis a ${width.toInt()}x${size.height.toInt()}px',
        (tester) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      if (width == 320) {
        tester.platformDispatcher.textScaleFactorTestValue = 1.3;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      }
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Directory directory;
      late LibraryController controller;
      final engine = EmptyEngine();
      final deezer = DeezerConnectionController(EmptySession(), engine);
      final captureKey = GlobalKey();
      if (Platform.environment['DD_LAYOUT_OUTPUT'] != null) {
        final fonts = FontLoader('Manrope')
          ..addFont(rootBundle.load('assets/fonts/Manrope.ttf'));
        await fonts.load();
        final icons = FontLoader('MaterialIcons')
          ..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'));
        await icons.load();
      }
      await tester.runAsync(() async {
        directory = await Directory.systemTemp.createTemp('dd-layout-');
        final repository =
            LibraryRepository(AppDatabase('${directory.path}/test.db'));
        await repository.database.initialize();
        controller = LibraryController(
            repository: repository,
            files: DesktopFiles(),
            spotify: const SpotifyImporter(BoundedHttp()),
            csv: const CsvImporter(),
            catalog: const DeezerCatalog(BoundedHttp()),
            music: MusicResolver(engine, deezer),
            downloader: DownloadService(const BoundedHttp(), rootBundle));
        controller.outputDirectory = directory.path;
        await controller.loadExample();
        final example = controller.current!;
        await CollectionOrganizationRepository(repository.database)
            .rename(example.id, example.name, themeColor: 0xD99052);
        // Visual metadata fixtures only; no provider is contacted or downloaded.
        final rows = (await repository.page(controller.current!.id)).items;
        await repository.linkSource(rows[0],
            url: 'https://www.deezer.com/track/123',
            kind: SourceKind.deezerFull);
        await repository.linkSource(rows[1],
            url: 'https://music.youtube.com/watch?v=abcdefghijk',
            kind: SourceKind.youtubeMusic);
        await fixtureDownloadMembership(
            repository.database, rows.first.collectionId);
        await controller.refresh();
        controller.clearMessage();
      });
      final connections =
          TrackhopConnection(const FlutterSecureStorage(), localDesktop: true);
      await tester.pumpWidget(RepaintBoundary(
          key: captureKey,
          child: DefinitiveDownloaderApp(
              controller: controller, connections: connections)));
      await tester.pumpAndSettle();
      final home = tester.widget<HomeWorkspace>(find.byType(HomeWorkspace));
      await tester.runAsync(home.controller.refresh);
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Visão geral'), findsOneWidget);
      expect(find.text('Meus arquivos'), findsOneWidget);
      expect(find.textContaining('O que vem'), findsNothing);
      final homeImport = find.descendant(
          of: find.byType(HomeWorkspace),
          matching: find.text('Importar playlist'));
      expect(homeImport, findsOneWidget);
      final surface =
          tester.getRect(find.byKey(const ValueKey('app-edge-to-edge')));
      expect(surface.left, 0);
      expect(surface.right, width);
      expect(tester.takeException(), isNull);
      await capture(tester, captureKey, 'home-${width.toInt()}');
      final nav = width < 780
          ? find.byType(MobileNavigation)
          : find.byType(LibrarySidebar);
      await tester.tap(homeImport);
      await tester.pumpAndSettle();
      final playlistUrl = find.byKey(const ValueKey('playlist-url'));
      expect(tester.widget<TextField>(playlistUrl).focusNode!.hasFocus, isTrue);
      expect(find.text('Playlists'), findsOneWidget);
      await ioUntil(
          tester,
          () => find
              .byKey(ValueKey(
                  'collection-open-${controller.collections.first.id}'))
              .evaluate()
              .isNotEmpty);
      if (width == 1360 || width == 390) {
        for (var attempt = 0; attempt < 2; attempt++) {
          await tester.enterText(find.byKey(const ValueKey('playlist-url')),
              'https://example.org/invalido');
          await tester
              .runAsync(() => tester.tap(find.text('Importar por link')));
          await tester.runAsync(controller.refresh);
          await tester.pumpAndSettle();
          expect(find.byKey(const ValueKey('app-notice')), findsOneWidget);
          expect(find.text('Cole um link de playlist de open.spotify.com.'),
              findsOneWidget);
          if (attempt == 0) {
            await capture(
                tester, captureKey, 'notice-invalid-link-${width.toInt()}');
          }
          await tester.tap(find.text('OK'));
          await tester.pumpAndSettle();
          expect(controller.message, isEmpty);
        }
      }

      await capture(tester, captureKey, 'collections-${width.toInt()}');
      if (width == 1360 && Platform.environment['DD_LAYOUT_OUTPUT'] != null) {
        final pointer =
            await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
        await pointer.addPointer(location: Offset.zero);
        await pointer.moveTo(tester.getCenter(find.byKey(
            ValueKey('collection-open-${controller.collections.first.id}'))));
        await tester.pumpAndSettle();
        await capture(tester, captureKey, 'collections-hover-${width.toInt()}');
        await pointer.removePointer();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.byKey(const ValueKey('playlist-import-options')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Conexões'));
      await tester.pumpAndSettle();
      expect(find.text('Conectar Trackhop'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Entrar na Deezer'),
          findsOneWidget);
      expect(find.text('Sessão Deezer (ARL)'), findsNothing);
      await capture(tester, captureKey, 'music-connections-${width.toInt()}');
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      final exampleCard = find.byKey(
          ValueKey('collection-open-${controller.collections.first.id}'));
      await tester.ensureVisible(exampleCard);
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(exampleCard));
      await tester.runAsync(() => controller.refresh());
      await tester.pumpAndSettle();
      expect(find.byTooltip('Baixar selecionadas'), findsOneWidget);
      final back = find.descendant(
          of: find.byType(CategoryTabs),
          matching: find.byTooltip('Voltar às coleções'));
      expect(back, findsOneWidget);
      if (width == 1360) {
        await tester
            .tap(find.descendant(of: nav, matching: find.text('Início')));
        await tester.pumpAndSettle();
        await tester.tap(homeImport);
        await tester.pumpAndSettle();
        expect(
            tester.widget<TextField>(playlistUrl).focusNode!.hasFocus, isTrue);
        expect(find.text('Faixa / artista'), findsNothing);
        final example = find.byKey(
            ValueKey('collection-open-${controller.collections.first.id}'));
        await ioUntil(tester, () => example.evaluate().isNotEmpty);
        await tester.runAsync(() => tester.tap(example));
        await tester.runAsync(controller.refresh);
        await tester.pumpAndSettle();
      }
      expect(find.text('Faixa / artista'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Iniciar conferência'),
          findsOneWidget);
      expect(find.text('Selecionar todas'), findsNothing);
      if (width == 1360 || width == 390) {
        final trackId = controller.page.items.first.id;
        await tester.runAsync(() async {
          await controller.repository.markForReview(trackId);
          await controller.refresh();
        });
        await tester.pumpAndSettle();
        expect(
            tester
                .widget<Material>(find.byKey(ValueKey('track-row-$trackId')))
                .color,
            Color.alphaBlend(
                const Color(0xFFD99052).withAlpha(60), Colors.white));
        if (width == 1360) {
          final warning = find.descendant(
              of: find.byKey(ValueKey('track-row-$trackId')),
              matching: find.text('Conferir'));
          final ink = tester.widget<Text>(warning).style!.color!;
          final surface = Color.alphaBlend(
              const Color(0xFFD99052).withAlpha(82), Colors.white);
          expect(
              (surface.computeLuminance() + .05) /
                  (ink.computeLuminance() + .05),
              greaterThanOrEqualTo(4.5));
          expect(ink, isNot(const Color(0xFFA01F45)));
        }
        await capture(tester, captureKey, 'review-highlight-${width.toInt()}');
        final filter = find.byKey(ValueKey('track-filter-${controller.view}'));
        await tester.ensureVisible(filter);
        await tester.tap(filter);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Conferir').last);
        await tester.pumpAndSettle();
        await ioUntil(tester,
            () => controller.view == 'review' && controller.page.total == 1);
        await capture(tester, captureKey, 'review-filter-${width.toInt()}');
        await tester.enterText(
            find.byKey(const ValueKey('track-search')), 'não existe');
        await tester.pump(const Duration(milliseconds: 350));
        await ioUntil(tester, () => controller.page.total == 0);
        expect(find.text('Nenhuma faixa neste filtro.'), findsOneWidget);
        await tester.tap(find.byTooltip('Limpar pesquisa de faixas'));
        await ioUntil(tester, () => controller.page.total == 1);
        await tester.tap(find.byKey(const ValueKey('track-filter-review')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Todas').last);
        await tester.pumpAndSettle();
        await ioUntil(
            tester,
            () =>
                controller.view == 'collections' && controller.page.total == 6);
        if (width == 1360) {
          await tester.tap(find.byKey(const ValueKey('track-sort-name')));
          await ioUntil(tester, () => controller.trackSort == TrackSort.name);
          await tester.tap(find.byKey(const ValueKey('track-sort-name')));
          await ioUntil(
              tester,
              () =>
                  controller.trackDescending &&
                  controller.page.items.first.displayTitle ==
                      'Ponto de encontro');
          expect(controller.page.items.first.displayTitle, 'Ponto de encontro');
          await tester.tap(find.byKey(const ValueKey('track-sort-duration')));
          await ioUntil(
              tester,
              () =>
                  controller.trackSort == TrackSort.duration &&
                  controller.page.items.first.position == 1);
          expect(controller.page.items.first.position, 1);
        }
        await tester.runAsync(() async {
          await controller.repository.confirmSource(trackId);
          controller.trackSort = TrackSort.position;
          controller.trackDescending = false;
          await controller.refresh();
        });
        await tester.pumpAndSettle();
      }

      final selectAll = find.byKey(const ValueKey('select-all-collection'));
      await tester
          .runAsync(() => controller.select(controller.page.items.first, true));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(selectAll).value, isNull);
      Future<void> waitSelection(int expected) async {
        await tester.runAsync(() async {
          for (var i = 0; i < 30; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 10));
            await controller.refresh();
            if (controller.page.filteredSelectedCount == expected) break;
          }
        });
        await tester.pumpAndSettle();
        expect(controller.page.filteredSelectedCount, expected);
      }

      await tester.runAsync(() => tester.tap(selectAll));
      await waitSelection(controller.page.total);
      await tester.runAsync(() => tester.tap(selectAll));
      await waitSelection(0);
      if (width == 1360 || width == 390) {
        await tester.runAsync(() async {
          await fixtureEditingLock(
              controller.repository.database, controller.current!.id, true);
          await controller.refresh();
        });
        await tester.pumpAndSettle();
        expect(
            find.byTooltip('Por que a edição está bloqueada?'), findsNothing);
        expect(controller.current!.editingLocked, isTrue);
        await capture(
            tester, captureKey, 'playlist-without-lock-${width.toInt()}');
        await tester.runAsync(() async {
          await fixtureEditingLock(
              controller.repository.database, controller.current!.id, false);
          await controller.refresh();
        });
        await tester.pumpAndSettle();
      }

      if (width >= 1360) {
        expect(find.text('Deezer'), findsOneWidget);
        expect(find.text('YouTube Music'), findsOneWidget);
      }
      expect(tester.takeException(), isNull);
      await capture(tester, captureKey, 'music-library-${width.toInt()}');
      await tester.tap(find.text('1. Abertura'),
          buttons: kSecondaryMouseButton);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Editar faixa'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('edit-track-position')), findsOneWidget);
      await capture(tester, captureKey, 'edit-track-${width.toInt()}');
      await tester.ensureVisible(find.text('Cancelar'));
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => controller.selectCollection(false));
      await tester.pumpAndSettle();
      final firstCheck = find.descendant(
          of: find.ancestor(
              of: find.text('1. Abertura'),
              matching: find.byWidgetPredicate((w) =>
                  w.key is ValueKey<String> &&
                  (w.key as ValueKey<String>).value.startsWith('track-row-'))),
          matching: find.byType(Checkbox));
      await tester.ensureVisible(firstCheck);
      await tester.tap(firstCheck);
      await ioUntil(tester, () => controller.page.selectedCount == 1);
      await tester.ensureVisible(find.text('1. Abertura'));
      await tester.tap(find.text('1. Abertura'));
      await ioUntil(
          tester, () => find.text('Conferência').evaluate().isNotEmpty);
      expect(find.text('Conferência'), findsOneWidget);
      expect(controller.page.selectedCount, 1,
          reason: 'Abrir a faixa pela linha não altera a seleção.');
      final conferenceHeader = find.byKey(const ValueKey('conference-header'));
      final headerBounds = tester.getRect(conferenceHeader);
      for (final label in ['Correspondência', 'Informações']) {
        final tab = find.descendant(
            of: conferenceHeader,
            matching: find.widgetWithText(OutlinedButton, label));
        final tabBounds = tester.getRect(tab);
        expect(tabBounds.left, greaterThanOrEqualTo(headerBounds.left + 12));
        expect(tabBounds.right, lessThanOrEqualTo(headerBounds.right - 12));
        expect(tabBounds.bottom, lessThanOrEqualTo(headerBounds.bottom - 8));
      }
      await capture(tester, captureKey, 'verification-${width.toInt()}');
      const audioUrl = 'https://music.youtube.com/watch?v=zyxwvutsrqp';
      await tester.runAsync(() async {
        final track = controller.focused!;
        await controller.repository.saveCandidates(track.id, [
          const Candidate(
              title: 'Versão de vídeo para revisão',
              artist: 'Pessoa',
              album: '',
              durationMs: 7000,
              pageUrl: 'https://www.youtube.com/watch?v=abcdefghijk',
              previewUrl: '',
              coverUrl: '',
              kind: SourceKind.youtube,
              recordingType: 'MUSIC_VIDEO_TYPE_OMV'),
          if (width == 1360)
            const Candidate(
                title: 'Versão de áudio para usar',
                artist: 'Pessoa',
                album: '',
                durationMs: 4000,
                pageUrl: audioUrl,
                previewUrl: '',
                coverUrl: '',
                kind: SourceKind.youtubeMusic,
                recordingType: 'MUSIC_VIDEO_TYPE_ATV'),
        ]);
        controller.focus(track);
        controller.candidates =
            await controller.repository.musicCandidates(track.id);
        await controller.refresh();
      });
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Versão de vídeo para revisão'));
      await tester.tap(find.text('Versão de vídeo para revisão'));
      await tester.pumpAndSettle();
      final approveVideo =
          find.widgetWithText(FilledButton, 'Aprovar videoclipe');
      await tester.ensureVisible(approveVideo);
      await tester.tap(approveVideo);
      await tester.pumpAndSettle();
      expect(find.text('Aprovar esta versão'), findsOneWidget);
      expect(find.textContaining('Duração desta versão:'), findsOneWidget);
      await capture(tester, captureKey, 'approve-video-${width.toInt()}');
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(
          controller.focused!.sourceAuthorization, SourceAuthorization.catalog);
      if (width == 1360) {
        final previousSource = controller.focused!.mediaUrl;
        final audio = find.text('Versão de áudio para usar');
        await tester.ensureVisible(audio);
        await tester.tap(audio);
        await tester.pumpAndSettle();
        expect(controller.focused!.mediaUrl, previousSource);
        final useAudio = find.widgetWithText(FilledButton, 'Usar esta versão');
        await tester.ensureVisible(useAudio);
        final flag = find.byTooltip('Marcar para revisão');
        expect(tester.getCenter(useAudio).dy, tester.getCenter(flag).dy);
        expect(tester.getRect(useAudio).right,
            lessThan(tester.getRect(flag).left));
        await tester.runAsync(() => tester.tap(useAudio));
        await ioUntil(tester, () => controller.focused?.mediaUrl == audioUrl);
        expect(controller.focused!.status, isNot(TrackStatus.downloading));
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.byTooltip('Informar link manualmente'));
      await tester.runAsync(
          () => tester.tap(find.byTooltip('Informar link manualmente')));
      await tester.pumpAndSettle();
      await tester.enterText(
          find.byType(TextFormField), 'https://example.org/manual.mp3');
      await tester.runAsync(() => tester.tap(find.text('Aplicar link')));
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (controller.focused?.hasManualSource != true &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      await tester.pumpAndSettle();
      expect(controller.focused!.hasManualSource, isTrue,
          reason: controller.message);
      expect(find.byKey(const ValueKey('app-notice')), findsOneWidget);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.text('Ouvir prévia'), findsNothing);
      if (width == 1360 || width == 390) {
        // Presentation fixture only: no file or completed download is claimed.
        await tester.runAsync(() async {
          await fixtureTrackStatus(controller.repository.database,
              controller.focused!.id, 'completed');
          await controller.refresh();
        });
        await tester.pumpAndSettle();
        expect(find.text('Álbum original'), findsOneWidget);
        final inspectorTabs = find.descendant(
            of: find.byType(TrackInspector),
            matching: find.byType(CategoryTabs));
        await tester.tap(find.descendant(
            of: inspectorTabs, matching: find.text('Correspondência')));
        await tester.pumpAndSettle();
        await tester.ensureVisible(find.byTooltip('Ver fonte vinculada'));
        await tester.tap(find.byTooltip('Ver fonte vinculada'));
        await tester.pumpAndSettle();
        expect(find.text('Fonte da faixa concluída'), findsOneWidget);
        expect(find.byTooltip('Informar link manualmente'), findsNothing);
        await capture(
            tester, captureKey, 'notice-completed-source-${width.toInt()}');
        await tester.tap(find.text('OK'));
        await tester.pumpAndSettle();
        await tester.runAsync(() async {
          await fixtureTrackStatus(
              controller.repository.database, controller.focused!.id, 'ready');
          await controller.refresh();
        });
        await tester.pumpAndSettle();
      }

      expect(controller.page.selectedCount, 1);
      if (width < 1360) {
        await tester.tap(find.byTooltip('Fechar conferência'));
        await tester.pumpAndSettle();
      }
      await tester.ensureVisible(find.text('Downloads'));
      await tester.pumpAndSettle();
      await tester.runAsync(() => tester.tap(find.text('Downloads')));
      await tester.pump();
      final downloadsWidget =
          tester.widget<DownloadWorkspace>(find.byType(DownloadWorkspace));
      await tester.runAsync(() => downloadsWidget.controller.refresh());
      await tester.pump();
      await tester.pumpAndSettle();
      // SQLite isolates are outside the fake frame clock used by pumpAndSettle.
      // Wait for the rendered list to consume the already persisted source.
      for (var frame = 0;
          frame < 10 && find.textContaining('MP3 vinculado').evaluate().isEmpty;
          frame++) {
        await tester.runAsync(() => Future<void>.delayed(Duration.zero));
        await tester.pump(const Duration(milliseconds: 16));
      }
      if (width == 1360 && size.height == 820) {
        expect(tester.getSize(find.byType(DownloadTable)).height,
            greaterThan(400));
      }
      if (width >= 1360) {
        final viewport = tester.getRect(find.byType(DownloadTable));
        expect(find.text('Gerenciador de downloads'), findsNothing);
        final search =
            tester.getRect(find.byKey(const ValueKey('download-search-music')));
        final toolbar = tester.getRect(find.byType(DownloadToolbar));
        expect(search.center.dy, closeTo(toolbar.center.dy, .01));
        final count =
            tester.getRect(find.byKey(const ValueKey('download-record-count')));
        expect(count.top, greaterThanOrEqualTo(viewport.bottom));
        expect(count.right, closeTo(viewport.right, .01));
        for (final column in downloadColumns.take(downloadColumns.length - 1)) {
          final cell = tester
              .getRect(find.byKey(ValueKey('download-column-${column.key}')));
          expect(cell.left, greaterThanOrEqualTo(viewport.left),
              reason: column.key);
          expect(cell.right, lessThanOrEqualTo(viewport.right - 12 + .01),
              reason: '${column.key} deve aparecer sem rolagem horizontal.');
        }
        expect(find.text('Recebido'), findsOneWidget);
        if (width == 1360) {
          expect(
              tester
                  .getRect(
                      find.byKey(const ValueKey('download-column-destination')))
                  .right,
              greaterThan(viewport.right));
        }
      }
      await capture(tester, captureKey, 'music-downloads-${width.toInt()}');
      if (width == 1360 || width == 390) {
        final c = downloadsWidget.controller;
        c.selectFiltered(true);
        await tester.pumpAndSettle();
        final nameHeader = find.byKey(const ValueKey('sort-download-name'));
        await tester.ensureVisible(nameHeader);
        await tester.runAsync(() => tester.tap(nameHeader));
        await tester.runAsync(c.refresh);
        await tester.pumpAndSettle();
        expect(c.downloadSort, DownloadSort.name);
        expect(c.downloadDescending, isFalse);
        expect(c.selection, isEmpty);
        await capture(tester, captureKey, 'music-sorted-name-${width.toInt()}');
        await tester.runAsync(() => tester.tap(nameHeader));
        await tester.runAsync(c.refresh);
        await tester.pumpAndSettle();
        expect(c.downloadDescending, isTrue);
        await capture(tester, captureKey, 'music-sorted-desc-${width.toInt()}');
        c.downloadSort = null;
        c.downloadDescending = false;
        await tester.runAsync(c.refresh);
        await tester.pumpAndSettle();
      }

      expect(find.textContaining('MP3 vinculado'), findsOneWidget,
          reason:
              '${downloadsWidget.controller.category}: ${downloadsWidget.controller.downloads.items.map((e) => e.track.sourceLabel).join(', ')}');
      final downloadSearch =
          find.byKey(const ValueKey('download-search-music'));
      await tester.enterText(downloadSearch, 'Nada com este nome');
      await tester.pump(const Duration(milliseconds: 650));
      await tester.runAsync(() =>
          downloadsWidget.controller.searchDownloads('Nada com este nome'));
      await tester.pumpAndSettle();
      for (var frame = 0;
          frame < 30 && downloadsWidget.controller.downloads.total != 0;
          frame++) {
        await tester.runAsync(downloadsWidget.controller.refresh);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(downloadsWidget.controller.downloads.total, 0);
      expect(
          find.byKey(const ValueKey('download-table-header')), findsOneWidget);
      expect(find.text('Nenhum download neste filtro'), findsNothing);
      expect(find.text('Adicione faixas em Músicas → Coleções.'), findsNothing);
      await capture(tester, captureKey, 'empty-downloads-${width.toInt()}');
      await tester.tap(find.byTooltip('Limpar busca de downloads'));
      await tester.pump(const Duration(milliseconds: 650));
      await tester
          .runAsync(() => downloadsWidget.controller.searchDownloads(''));
      await tester.pumpAndSettle();
      for (var frame = 0;
          frame < 30 && downloadsWidget.controller.downloads.total == 0;
          frame++) {
        await tester.runAsync(downloadsWidget.controller.refresh);
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(downloadsWidget.controller.downloadQuery, isEmpty);
      expect(downloadsWidget.controller.downloads.total, greaterThan(0));
      downloadsWidget.controller.selectFiltered(true);
      await tester.pumpAndSettle();
      await capture(tester, captureKey, 'music-tools-active-${width.toInt()}');
      final startButton = find
          .descendant(
              of: find.byType(DownloadToolbar),
              matching: find.byType(IconButton))
          .first;
      await tester.ensureVisible(startButton);
      await tester.pumpAndSettle();
      final startMaterial = find
          .descendant(of: startButton, matching: find.byType(Material))
          .first;
      final restingColor = tester.widget<Material>(startMaterial).color;
      final restingBounds = tester.getRect(startButton);
      final hoverPointer =
          await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
      await hoverPointer.addPointer(location: Offset.zero);
      await hoverPointer.moveTo(tester.getCenter(startButton));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 40));
      final midWidth = tester.getRect(startButton).width;
      expect(midWidth, closeTo(restingBounds.width, .01));
      await tester.pumpAndSettle();
      expect(
          tester.getRect(startButton).width, closeTo(restingBounds.width, .01));
      expect(tester.widget<Material>(startMaterial).color, isNot(restingColor));
      await capture(tester, captureKey, 'music-play-hover-${width.toInt()}');
      final addButton = find.descendant(
          of: find.byType(DownloadToolbar),
          matching: find.byTooltip('Adicionar links'));
      await tester.ensureVisible(addButton);
      await tester.pumpAndSettle();
      await hoverPointer.moveTo(tester.getCenter(addButton));
      await tester.pumpAndSettle();
      expect(
          tester.getRect(startButton).width, closeTo(restingBounds.width, .01));
      await capture(tester, captureKey, 'music-add-hover-${width.toInt()}');
      await hoverPointer.removePointer();
      await tester.pumpAndSettle();
      for (var column = 1; column < downloadColumns.length; column++) {
        downloadsWidget.controller.resizeColumn(column, 0);
      }
      await tester.runAsync(downloadsWidget.controller.saveColumnWidths);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await capture(
          tester, captureKey, 'music-columns-compact-${width.toInt()}');
      final c = downloadsWidget.controller;
      final previousRevision = c.tableRevision;
      final summaryBeforeReset = await tester.runAsync(c.repository.summary);
      await tester.enterText(
          find.byKey(const ValueKey('download-search-music')),
          'busca temporária');
      c.downloadSort = DownloadSort.provider;
      c.downloadDescending = true;
      c.filter = DownloadFilter.failed;
      await tester.ensureVisible(find.byTooltip('Resetar tabela'));
      await tester.runAsync(() => tester.tap(find.byTooltip('Resetar tabela')));
      await tester.runAsync(c.refresh);
      await tester.pump(const Duration(milliseconds: 650));
      await tester.pumpAndSettle();
      expect(c.columnWidths, downloadColumns.map((column) => column.width));
      expect(await tester.runAsync(c.repository.columnWidths), c.columnWidths);
      expect(c.downloadQuery, isEmpty);
      expect(c.filter, DownloadFilter.all);
      expect(c.downloadSort, isNull);
      expect(c.downloadDescending, isFalse);
      expect(c.tableRevision, previousRevision + 1);
      expect(c.selection, isEmpty);
      final summaryAfterReset = await tester.runAsync(c.repository.summary);
      expect(summaryAfterReset!.records, summaryBeforeReset!.records);
      expect(summaryAfterReset.completed, summaryBeforeReset.completed);
      final tableScrolls = find.descendant(
          of: find.byType(DownloadTable), matching: find.byType(Scrollable));
      for (final scroll in tableScrolls.evaluate()) {
        expect(
            ((scroll as StatefulElement).state as ScrollableState)
                .position
                .pixels,
            0);
      }
      expect(
          tester
              .widget<TextField>(
                  find.byKey(const ValueKey('download-search-music')))
              .controller!
              .text,
          isEmpty);
      expect(find.byTooltip('Aumentar prioridade'), findsNothing);
      expect(find.byTooltip('Diminuir prioridade'), findsNothing);
      expect(find.byTooltip('Restaurar colunas'), findsNothing);
      expect(find.byTooltip('Adicionar links'), findsOneWidget);
      expect(find.text('Adicionar links'), findsNothing);

      downloadsWidget.controller.selectFiltered(false);
      await tester.pumpAndSettle();
      expect(find.byTooltip('Pausar fila'), findsOneWidget);
      final tools = find.descendant(
          of: find.byType(DownloadToolbar), matching: find.byType(IconButton));
      expect(tools, findsNWidgets(8));
      final toolY = tester.getRect(tools.first).center.dy;
      for (var index = 1; index < 8; index++) {
        expect(tester.getRect(tools.at(index)).center.dy, toolY);
      }
      await tester.ensureVisible(find.byTooltip('Remover da fila'));
      await tester.pumpAndSettle();
      await capture(tester, captureKey, 'music-tools-end-${width.toInt()}');
      await tester.ensureVisible(find.byTooltip('Iniciar selecionados'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await capture(tester, captureKey, 'music-downloads-${width.toInt()}');
      await tester.ensureVisible(find.byTooltip('Adicionar links'));
      await tester.tap(find.byTooltip('Adicionar links'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('extra-music-links')), findsOneWidget);
      if (width == 1360 || width == 390) {
        await tester.enterText(
            find.byKey(const ValueKey('extra-music-links')), 'inválido');
        await tester.runAsync(() => tester.tap(find.text('Adicionar')));
        await tester.runAsync(controller.refresh);
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.byKey(const ValueKey('app-notice')), findsNothing);
        expect(controller.message, isEmpty);
        await capture(tester, captureKey, 'notice-links-form-${width.toInt()}');
      }

      expect(tester.takeException(), isNull);
      await capture(tester, captureKey, 'add-music-links-${width.toInt()}');
      await tester.ensureVisible(find.text('Cancelar'));
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Capturar áudio'));
      await tester.pumpAndSettle();
      expect(find.text('Capturar áudio'), findsWidgets);
      await capture(tester, captureKey, 'audio-capture-${width.toInt()}');
      await tester.tap(find.descendant(
          of: nav,
          matching: find.text(width < 780 ? 'Mídias' : 'Vídeos e Fotos')));
      await tester.pumpAndSettle();
      // Vídeos e Fotos opens on Coleções, like Músicas.
      expect(find.text('Playlists de mídias'), findsOneWidget);
      // With large text the button may start below the fold; it scrolls in.
      final create = find.byKey(const ValueKey('media-collection-create'),
          skipOffstage: false);
      await tester.ensureVisible(create);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('media-collection-create')),
          findsOneWidget);
      await capture(tester, captureKey, 'media-collections-${width.toInt()}');
      await tester.tap(find.text('Capturar mídias').first);
      await tester.pumpAndSettle();
      expect(find.text('Capturar mídias'), findsWidgets);
      await capture(tester, captureKey, 'media-capture-${width.toInt()}');
      final input =
          tester.getRect(find.byKey(const ValueKey('capture-url-media')));
      final analyze =
          tester.getRect(find.byKey(const ValueKey('capture-analyze-media')));
      expect(input.overlaps(analyze), isFalse);
      expect(analyze.top, greaterThan(input.bottom + 6));
      await tester
          .ensureVisible(find.byKey(const ValueKey('link-grabber-start')));
      expect(find.byKey(const ValueKey('link-grabber-start')), findsOneWidget);
      await tester.tap(find.text('Downloads'));
      await tester.pumpAndSettle();
      expect(
          find.byKey(const ValueKey('media-downloads-start')), findsOneWidget);
      await capture(tester, captureKey, 'media-downloads-${width.toInt()}');
      await tester
          .tap(find.descendant(of: nav, matching: find.text('Arquivos')));
      // History-only fixtures. These references do not represent provider downloads.
      await tester.runAsync(() async {
        final rows =
            (await controller.repository.page(controller.current!.id)).items;
        await controller.repository.setStatus(rows[4].id, TrackStatus.completed,
            localPath: '${directory.path}/Playlist Teste/faixa.mp3');
        await controller.repository.setStatus(rows[5].id, TrackStatus.completed,
            localPath: '${directory.path}/Arquivos locais/outra.mp3');
        await downloadsWidget.controller.refresh();
      });
      await tester.pump();
      await tester.pumpAndSettle();
      expect(find.text('Pasta principal'), findsOneWidget);
      await capture(tester, captureKey, 'history-${width.toInt()}');
      if (width == 1360 && Platform.environment['DD_LAYOUT_OUTPUT'] != null) {
        final pointer =
            await tester.createGesture(kind: ui.PointerDeviceKind.mouse);
        await pointer.addPointer(location: Offset.zero);
        await pointer.moveTo(tester.getCenter(find.text('Playlist Teste')));
        await tester.pumpAndSettle();
        await capture(tester, captureKey, 'history-hover-${width.toInt()}');
        await pointer.removePointer();
        await tester.pumpAndSettle();
      }
      await tester.tap(find.descendant(
          of: nav,
          matching: find.text(width < 780 ? 'Ajustes' : 'Configurações')));
      await tester.pumpAndSettle();
      expect(find.text('Qualidade preferencial'), findsOneWidget);
      await capture(tester, captureKey, 'settings-${width.toInt()}');
      await tester.ensureVisible(find.text('Formatos e conversão'));
      await tester.tap(find.text('Formatos e conversão'));
      await tester.pumpAndSettle();
      expect(find.textContaining('O fluxo musical atual salva MP3'),
          findsOneWidget);
      await tester.tap(find.text('Fechar'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      controller.dispose();
      connections.dispose();
      deezer.dispose();
      await tester.runAsync(() => directory.delete(recursive: true));
    },
        variant: TargetPlatformVariant(
            {width < 780 ? TargetPlatform.android : TargetPlatform.windows}));
  }
}
