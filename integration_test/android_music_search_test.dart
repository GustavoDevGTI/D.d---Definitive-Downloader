import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:path_provider/path_provider.dart';
import 'package:definitive_downloader/features/library/domain/models.dart';
import 'package:definitive_downloader/features/matching/android_music_engine.dart';
import 'package:definitive_downloader/features/matching/catalog_search_engine.dart';
import 'package:definitive_downloader/features/matching/music_stream.dart';
import 'package:definitive_downloader/features/player/data/android_audio_engine.dart';
import 'package:definitive_downloader/features/music_search/data/music_search_service.dart';
import 'package:definitive_downloader/features/music_search/domain/music_search.dart';

/// Real provider search on the device; runs only with live sources, never in
/// the offline rounds.
const live = bool.fromEnvironment('DD_ANDROID_LIVE_SOURCES');

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  testWidgets('Android pesquisa música e artista nas fontes reais',
      (tester) async {
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    final ready = Stopwatch()..start();
    final engine = await AndroidMusicEngine.installed();
    debugPrint('DD_ANDROID_TIMING health ${ready.elapsedMilliseconds} ms');
    expect(engine.available, isTrue, reason: engine.initializationError);
    // As in the app: Deezer/SoundCloud searches in Dart, the rest in the engine.
    final service = MusicSearchService(CatalogSearchEngine(engine));
    // The time to open Pesquisar and type: the spare worker gets ready.
    await Future<void>.delayed(const Duration(seconds: 10));
    final answered = <SearchSource>[];
    final firstOf = <SearchSource, Candidate>{};
    for (final source in SearchSource.values) {
      final clock = Stopwatch()..start();
      try {
        final found = await service.search(source, 'Imagine Dragons Believer');
        debugPrint('DD_ANDROID_TIMING search ${source.name} '
            '${clock.elapsedMilliseconds} ms');
        debugPrint('DD_ANDROID_SEARCH ${source.name} ${found.length} '
            '${found.take(2).map((c) => '${c.title} — ${c.artist}').join(' | ')}');
        if (found.isNotEmpty) {
          answered.add(source);
          firstOf[source] = found.first;
        }
        expect(found.every((c) => SearchSource.of(c.kind) == source), isTrue);
      } catch (error) {
        debugPrint('DD_ANDROID_SEARCH ${source.name} erro: $error');
      }
    }
    expect(answered.length, greaterThanOrEqualTo(2),
        reason: 'Pelo menos duas fontes responderam no aparelho.');
    final artist = await service.artist('Imagine Dragons');
    debugPrint('DD_ANDROID_SEARCH artista ${artist?.name} '
        '${artist?.top.length} ${artist?.top.firstOrNull?.title}');
    expect(artist?.name, 'Imagine Dragons');
    expect(artist!.top, isNotEmpty);
    expect(artist.top.first.previewUrl, startsWith('https://'));

    // "Ouvir": the platform's audio, prepared by the engine and played by
    // the Android player, for YouTube Music and SoundCloud.
    final player = AndroidAudioEngine();
    try {
      for (final source in [
        SearchSource.youtubeMusic,
        SearchSource.soundcloud
      ]) {
        final candidate = firstOf[source];
        if (candidate == null) continue;
        // The time to pick a result.
        await Future<void>.delayed(const Duration(seconds: 8));
        final clock = Stopwatch()..start();
        final url = await MusicStream(engine, temporary: getTemporaryDirectory)
            .url(candidate);
        debugPrint('DD_ANDROID_STREAM ${source.name} ${url?.host} '
            'preparado em ${clock.elapsed.inSeconds} s');
        expect(
            url?.scheme, source == SearchSource.soundcloud ? 'file' : 'https',
            reason: 'SoundCloud vira uma cópia temporária no Android.');
        var position = Duration.zero;
        var failed = false;
        final events = player.events.listen((event) {
          if (event.position != null) position = event.position!;
          if (event.failed) failed = true;
        });
        await player.open(url.toString());
        await player.play();
        for (var i = 0;
            i < 300 && position < const Duration(seconds: 2) && !failed;
            i++) {
          await Future<void>.delayed(const Duration(milliseconds: 100));
        }
        await player.stop();
        await events.cancel();
        debugPrint(
            'DD_ANDROID_STREAM ${source.name} tocou até $position falhou=$failed');
        expect(failed, isFalse);
        expect(position, greaterThanOrEqualTo(const Duration(seconds: 2)));
      }
    } finally {
      await player.dispose();
    }
    debugPrint('DD_ANDROID_SEARCH_OK');
  }, skip: !live, timeout: const Timeout(Duration(minutes: 10)));
}
