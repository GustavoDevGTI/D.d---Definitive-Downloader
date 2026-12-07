import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../../core/network/bounded_http.dart';
import '../downloads/download_cancellation.dart';
import '../downloads/transfer_progress.dart';
import '../importing/soundcloud_catalog.dart';
import 'deezer_download.dart';
import 'music_engine.dart';

/// Deezer and SoundCloud searches run in Dart, over their public catalogs,
/// on every platform; so does receiving a Deezer track and decoding its
/// blocks, with only the FFmpeg check left to the engine. The rest goes to the
/// engine. Dart answers without the worker's start-up, yt-dlp, or the slow
/// pure-Python block cipher of Android.
class CatalogSearchEngine implements MusicEngine, WarmMusicEngine {
  CatalogSearchEngine(this.engine,
      {this.http = const BoundedHttp(),
      SoundCloudCatalog? soundcloud,
      DeezerDirectDownload? deezerDownload,
      bool? dartSoundCloud})
      : dartSoundCloud = dartSoundCloud ?? !Platform.isAndroid,
        soundcloud = soundcloud ?? SoundCloudCatalog(),
        deezerDownload = deezerDownload ?? DeezerDirectDownload();
  final MusicEngine engine;
  final BoundedHttp http;
  final SoundCloudCatalog soundcloud;
  final DeezerDirectDownload deezerDownload;

  /// The SoundCloud search reads the site's scripts (megabytes) for its public
  /// client ID. On the Android emulator that took 12 s against 7.5 s in the
  /// engine, so Android keeps the engine (with its warm worker) for it.
  final bool dartSoundCloud;

  @override
  bool get available => engine.available;

  @override
  void warm() {
    if (engine case final WarmMusicEngine inner) inner.warm();
  }

  @override
  Future<Map<String, dynamic>> call(Map<String, dynamic> request,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress}) async {
    final candidate = request['candidate'];
    if (request['operation'] == 'download' &&
        candidate is Map<String, dynamic> &&
        candidate['kind'] == 'deezerFull') {
      return _deezerDownload(request, candidate,
          cancellation: cancellation, onStage: onStage, onProgress: onProgress);
    }
    final provider = request['provider'];
    if (request['operation'] != 'search' ||
        (provider != 'deezerFull' &&
            (provider != 'soundcloud' || !dartSoundCloud))) {
      return engine.call(request,
          cancellation: cancellation, onStage: onStage, onProgress: onProgress);
    }
    final query = request['query'];
    if (query is! String || query.length < 2 || query.length > 300) {
      throw const FormatException('A busca precisa de 2 a 300 caracteres.');
    }
    cancellation?.check();
    final candidates = provider == 'soundcloud'
        ? await soundcloud.search(query)
        : await deezer(query, isrc: request['isrc']);
    cancellation?.check();
    return {'candidates': candidates};
  }

  Future<Map<String, dynamic>> _deezerDownload(
      Map<String, dynamic> request, Map<String, dynamic> candidate,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress}) async {
    if (!engine.available) {
      throw const FormatException(
          'O motor musical não está instalado nesta plataforma.');
    }
    final directory = request['directory'];
    final expected = candidate['durationMs'];
    if (directory is! String || !Directory(directory).isAbsolute) {
      throw const FormatException('A pasta temporária precisa estar vazia.');
    }
    if (expected is! int || expected < 1000 || expected > 3600000) {
      throw const FormatException('Duração da faixa não confirmada.');
    }
    cancellation?.check();
    final actual = await deezerDownload.receive(
        candidate, '${request['arl'] ?? ''}', Directory(directory),
        cancellation: cancellation, onStage: onStage, onProgress: onProgress);
    cancellation?.check();
    // No account session goes to the engine for this step.
    return engine.call({
      'operation': 'finishAudio',
      'candidate': actual,
      'directory': directory,
      'outputTitle': request['outputTitle'] ?? '',
      'expectedMs': expected,
    }, cancellation: cancellation, onStage: onStage, onProgress: onProgress);
  }

  /// The public Deezer catalog: the exact recording by ISRC when it is known,
  /// otherwise up to 8 search results.
  Future<List<Map<String, dynamic>>> deezer(String query,
      {Object? isrc}) async {
    if (isrc is String &&
        RegExp(r'^[A-Za-z]{2}[A-Za-z0-9]{3}[0-9]{7}$').hasMatch(isrc)) {
      final row = await _json(Uri.https('api.deezer.com', '/track/isrc:$isrc'));
      if (row['id'] != null && row['error'] == null) {
        final exact = deezerCandidate(row);
        if (exact != null) return [exact];
      }
    }
    final payload = await _json(
        Uri.https('api.deezer.com', '/search', {'q': query, 'limit': '8'}));
    if (payload['error'] != null) {
      throw const FormatException('A Deezer recusou a busca.');
    }
    final rows = payload['data'];
    return [
      if (rows is List)
        for (final row in rows.take(8).whereType<Map<String, dynamic>>())
          if (deezerCandidate(row) case final candidate?) candidate
    ];
  }

  Future<Map<String, dynamic>> _json(Uri uri) async {
    final Object? value;
    try {
      value = jsonDecode(utf8.decode(await http.bytes(uri)));
    } on FormatException {
      throw const FormatException('A fonte retornou dados inválidos.');
    }
    if (value is! Map<String, dynamic>) {
      throw const FormatException('Resposta de catálogo inválida.');
    }
    return value;
  }

  /// The same candidate the engine built for a catalog row.
  static Map<String, dynamic>? deezerCandidate(Map<String, dynamic> row) {
    final id = '${row['id']}';
    if (!RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(id)) return null;
    final artist = row['artist'], album = row['album'];
    final duration = row['duration'];
    final cover = album is Map ? album['cover_big'] : null;
    return {
      'kind': 'deezerFull',
      'recordingType': 'DEEZER_TRACK',
      'title': _text(row['title']),
      'artist': _text(artist is Map ? artist['name'] : null),
      'album': _text(album is Map ? album['title'] : null),
      'durationMs': duration is num ? duration.round() * 1000 : 0,
      'pageUrl': 'https://www.deezer.com/track/$id',
      'coverUrl': cover is String ? cover : '',
      'isrc': _text(row['isrc']),
      'explicit': row['explicit_lyrics'],
    };
  }

  static String _text(Object? value) {
    final text = value == null ? '' : '$value';
    return (text.length > 500 ? text.substring(0, 500) : text)
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ');
  }
}
