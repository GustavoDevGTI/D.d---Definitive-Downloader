import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:definitive_downloader/app/theme.dart';
import 'package:definitive_downloader/core/network/bounded_http.dart';
import 'package:definitive_downloader/core/platform/desktop_files.dart';
import 'package:definitive_downloader/core/storage/database.dart';
import 'package:definitive_downloader/features/downloads/download_service.dart';
import 'package:definitive_downloader/features/importing/csv_importer.dart';
import 'package:definitive_downloader/features/importing/spotify_importer.dart';
import 'package:definitive_downloader/features/library/application/library_controller.dart';
import 'package:definitive_downloader/features/library/data/library_repository.dart';
import 'package:definitive_downloader/features/library/domain/models.dart';
import 'package:definitive_downloader/features/matching/deezer_catalog.dart';
import 'package:definitive_downloader/features/music_search/data/music_search_service.dart';
import 'package:definitive_downloader/features/music_search/presentation/music_search_workspace.dart';
import 'music_search_test.dart';
import 'widget_io.dart';

void main() {
  for (final width in [320.0, 1360.0]) {
    testWidgets('pesquisa de músicas em ${width.toInt()}px', (tester) async {
      tester.view.physicalSize = Size(width, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      late Directory temp;
      late LibraryController library;
      await tester.runAsync(() async {
        temp = await Directory.systemTemp.createTemp('dd-search-ui-');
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
      });
      final engine = SearchEngineFixture({
        'deezerFull': [
          deezerRow(11, 'Uma música com um título bem comprido para a linha'),
          deezerRow(12, 'Banda ao vivo'),
        ],
        'youtubeMusic': [youtubeMusicRow('bbbbbbbbbbb', 'Banda')],
        'soundcloud': [soundcloudRow(5, 'Banda remix')],
      }, failing: {
        'youtube'
      });
      Collection? opened;
      try {
        await tester.pumpWidget(MaterialApp(
            theme: appTheme(),
            home: Scaffold(
                body: Padding(
                    padding: const EdgeInsets.all(16),
                    child: MusicSearchWorkspace(
                        library: library,
                        service: MusicSearchService(engine,
                            http: DeezerHttpFixture(artist: 'Banda')),
                        onOpen: (playlist) => opened = playlist)))));
        await tester.enterText(
            find.byKey(const ValueKey('music-search-query')), 'banda');
        await tester.runAsync(
            () => tester.tap(find.byKey(const ValueKey('music-search-run'))));
        await ioUntil(
            tester,
            () => find
                .byKey(const ValueKey('music-search-artist'))
                .evaluate()
                .isNotEmpty);
        await tester.pumpAndSettle();
        expect(find.text('Mais tocadas de Banda · 3'), findsOneWidget);
        expect(find.text('Deezer · 2'), findsOneWidget);
        expect(find.textContaining('YouTube (vídeos): '), findsOneWidget,
            reason: 'A fonte fora do ar aparece como aviso curto.');
        expect(find.text('7 resultados'), findsOneWidget);
        expect(tester.takeException(), isNull);

        // Only the checkbox selects; then a new playlist with two songs.
        await tester.tap(find.text('Sucesso 1'));
        await tester.pump();
        expect(find.text('7 resultados'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('music-search-select-top')));
        await tester.pump();
        expect(find.text('3 selecionadas'), findsOneWidget);
        await tester.ensureVisible(
            find.byKey(const ValueKey('music-search-new-playlist')));
        await tester.pumpAndSettle();
        await tester
            .tap(find.byKey(const ValueKey('music-search-new-playlist')));
        await tester.pumpAndSettle();
        expect(
            tester
                .widget<TextField>(
                    find.byKey(const ValueKey('music-search-playlist-name')))
                .controller!
                .text,
            'Banda');
        expect(tester.takeException(), isNull);
        await tester.runAsync(() => tester
            .tap(find.byKey(const ValueKey('music-search-playlist-create'))));
        // The usual central notice, then the new playlist opens.
        await ioUntil(tester, () => find.text('OK').evaluate().isNotEmpty);
        expect(find.textContaining('Playlist “Banda” criada com 3 músicas'),
            findsOneWidget);
        await tester.tap(find.text('OK'));
        await ioUntil(tester, () => opened != null);
        expect(opened!.name, 'Banda');
        await tester.runAsync(() async {
          final tracks = (await library.repository.page(opened!.id)).items;
          expect(tracks.map((t) => t.mediaUrl), [
            'https://www.deezer.com/track/901',
            'https://www.deezer.com/track/902',
            'https://www.deezer.com/track/903',
          ]);
        });
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      } finally {
        await tester.pumpWidget(const SizedBox());
        library.dispose();
        await tester.runAsync(() => temp.delete(recursive: true));
      }
    });
  }
}
