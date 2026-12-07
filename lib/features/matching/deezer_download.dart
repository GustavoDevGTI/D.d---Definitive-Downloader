import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:path/path.dart' as p;
import '../../core/network/platform_trust.dart';
import '../downloads/download_cancellation.dart';
import '../downloads/transfer_progress.dart';
import 'deezer_audio.dart';

/// A CDN response: its status, redirect target, size and body.
class DeezerStream {
  const DeezerStream(this.status, this.body, {this.location, this.length});
  final int status;
  final String? location;
  final int? length;
  final Stream<List<int>> body;
}

/// The HTTP of a Deezer download. Only [account] carries the session cookie,
/// and only to www.deezer.com; nothing follows redirects by itself.
abstract interface class DeezerWeb {
  Future<Uint8List> account(Uri uri, String arl, {required int maximumBytes});
  Future<Uint8List> license(Uri uri, Object body);
  Future<DeezerStream> cdn(Uri uri);
  void close();
}

class IoDeezerWeb implements DeezerWeb {
  IoDeezerWeb(this._client);
  static Future<IoDeezerWeb> open() async =>
      IoDeezerWeb(HttpClient(context: await platformSecurityContext())
        ..connectionTimeout = const Duration(seconds: 12)
        ..idleTimeout = const Duration(seconds: 5));
  final HttpClient _client;

  @override
  Future<Uint8List> account(Uri uri, String arl,
      {required int maximumBytes}) async {
    if (uri.scheme != 'https' || uri.host != 'www.deezer.com') {
      throw const FormatException('Endereço Deezer inválido.');
    }
    final request =
        await _client.getUrl(uri).timeout(const Duration(seconds: 20));
    request.followRedirects = false;
    request.headers
      ..set('Origin', 'https://www.deezer.com')
      ..set('Referer', 'https://www.deezer.com/')
      ..set(HttpHeaders.cookieHeader, 'arl=$arl');
    return _read(await request.close().timeout(const Duration(seconds: 20)),
        maximumBytes);
  }

  @override
  Future<Uint8List> license(Uri uri, Object body) async {
    if (uri.scheme != 'https' || uri.host != 'media.deezer.com') {
      throw const FormatException('Endereço de licença inválido.');
    }
    final request =
        await _client.postUrl(uri).timeout(const Duration(seconds: 20));
    request.followRedirects = false;
    request.headers.contentType = ContentType.json;
    request.add(utf8.encode(jsonEncode(body)));
    return _read(
        await request.close().timeout(const Duration(seconds: 20)), 1 << 20);
  }

  @override
  Future<DeezerStream> cdn(Uri uri) async {
    final request =
        await _client.getUrl(uri).timeout(const Duration(seconds: 20));
    request.followRedirects = false;
    final response = await request.close().timeout(const Duration(seconds: 20));
    return DeezerStream(
        response.statusCode, response.timeout(const Duration(seconds: 20)),
        location: response.headers.value(HttpHeaders.locationHeader),
        length: response.contentLength >= 0 ? response.contentLength : null);
  }

  static Future<Uint8List> _read(HttpClientResponse response, int limit) async {
    if (response.statusCode != 200) {
      await response.drain<void>().catchError((Object _) {});
      throw const FormatException('A Deezer recusou a solicitação.');
    }
    if (response.contentLength > limit) {
      throw const FormatException('Resposta acima do limite de leitura.');
    }
    final output = BytesBuilder(copy: false);
    await for (final chunk in response.timeout(const Duration(seconds: 20))) {
      if (output.length + chunk.length > limit) {
        throw const FormatException('Resposta acima do limite de leitura.');
      }
      output.add(chunk);
    }
    return output.takeBytes();
  }

  @override
  void close() => _client.close(force: true);
}

/// Receives a complete Deezer track and decodes its blocks in Dart, writing
/// `received.mp3` into an empty staging folder. The engine then only checks
/// it with FFmpeg and writes the tags (operation `finishAudio`).
class DeezerDirectDownload {
  DeezerDirectDownload([Future<DeezerWeb> Function()? web])
      : _web = web ?? IoDeezerWeb.open;
  final Future<DeezerWeb> Function() _web;
  static const maximumBytes = 80000000;

  /// The track ID of a candidate page, as the engine checked it.
  static String trackId(Object? pageUrl) {
    final page = Uri.tryParse(pageUrl is String ? pageUrl : '');
    final match = page == null ||
            page.scheme != 'https' ||
            page.host != 'www.deezer.com' ||
            page.hasQuery ||
            page.hasFragment
        ? null
        : RegExp(r'^/track/([1-9][0-9]{0,18})$').firstMatch(page.path);
    if (match == null) throw const FormatException('Endereço Deezer inválido.');
    return match[1]!;
  }

  /// Writes `received.mp3` into [directory] and returns the actual metadata.
  Future<Map<String, dynamic>> receive(
      Map<String, dynamic> candidate, String arl, Directory directory,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress}) async {
    if (!RegExp(r'^[A-Za-z0-9_-]{80,2048}$').hasMatch(arl)) {
      throw const FormatException(
          'Sessão Deezer inválida. Conecte a conta novamente em Conexões.');
    }
    final id = trackId(candidate['pageUrl']);
    if (await directory.list().isEmpty == false) {
      throw const FormatException('A pasta temporária precisa estar vazia.');
    }
    final web = await _web();
    try {
      final options = await _user(web, arl);
      cancellation?.check();
      final quality = options['can_stream_hq'] == true ||
              (options['web_sound_quality'] is Map &&
                  (options['web_sound_quality'] as Map)['high'] == true)
          ? 'MP3_320'
          : 'MP3_128';
      final html = utf8.decode(
          await web.account(Uri.https('www.deezer.com', '/us/track/$id'), arl,
              maximumBytes: 5000000),
          allowMalformed: true);
      final row = trackState(html);
      final token = row['TRACK_TOKEN'];
      if (token is! String || token.isEmpty || '${row['SNG_ID']}' != id) {
        throw const FormatException(
            'A Deezer não forneceu uma faixa completa compatível.');
      }
      cancellation?.check();
      final media = _json(
          await web.license(Uri.https('media.deezer.com', '/v1/get_url'), {
        'license_token': options['license_token'],
        'track_tokens': [token],
        'media': [
          {
            'type': 'FULL',
            'formats': [
              {'cipher': 'BF_CBC_STRIPE', 'format': quality}
            ]
          }
        ],
      }));
      final data = media['data'];
      final first = data is List && data.isNotEmpty ? data.first : null;
      if (first is! Map || first['errors'] != null) {
        throw const FormatException(
            'A Deezer não autorizou a faixa completa neste formato.');
      }
      final url = _sourceUrl(first);
      onStage?.call('Recebendo faixa da Deezer');
      await _receive(web, url, id, File(p.join(directory.path, 'received.mp3')),
          cancellation, onProgress);
      return {
        ...candidate,
        'title': _text(row['SNG_TITLE']),
        'artist': _text(row['ART_NAME']),
        'album': _text(row['ALB_TITLE']),
      };
    } finally {
      web.close();
    }
  }

  Future<Map<String, dynamic>> _user(DeezerWeb web, String arl) async {
    final payload = _json(await web.account(
        Uri.https('www.deezer.com', '/ajax/gw-light.php', {
          'method': 'deezer.getUserData',
          'input': '3',
          'api_version': '1.0',
          'api_token': '',
        }),
        arl,
        maximumBytes: 2 << 20));
    final results = payload['results'];
    final user = results is Map ? results['USER'] : null;
    final options = user is Map ? user['OPTIONS'] : null;
    if (user is! Map ||
        user['USER_ID'] == null ||
        user['USER_ID'] == 0 ||
        options is! Map<String, dynamic> ||
        options['license_token'] is! String ||
        (options['license_token'] as String).isEmpty) {
      throw const FormatException(
          'A sessão Deezer expirou ou não foi autorizada.');
    }
    return options;
  }

  static Uri _sourceUrl(Map<dynamic, dynamic> first) {
    try {
      final url = ((first['media'] as List).first['sources'] as List)
          .first['url'] as String;
      return Uri.parse(url);
    } catch (_) {
      throw const FormatException('A Deezer não retornou uma fonte completa.');
    }
  }

  static bool _cdn(Uri uri) =>
      uri.scheme == 'https' &&
      uri.userInfo.isEmpty &&
      (uri.host == 'dzcdn.net' || uri.host.endsWith('.dzcdn.net'));

  Future<void> _receive(
      DeezerWeb web,
      Uri url,
      String id,
      File target,
      DownloadCancellation? cancellation,
      void Function(TransferProgress)? onProgress) async {
    for (var redirect = 0; redirect < 4; redirect++) {
      if (!_cdn(url)) {
        throw const FormatException(
            'A Deezer indicou um endereço não permitido.');
      }
      final response = await web.cdn(url);
      if (response.status >= 300 && response.status < 400) {
        unawaited(response.body.drain<void>().catchError((Object _) {}));
        url = url.resolve(response.location ?? '');
        continue;
      }
      if (response.status != 200) {
        unawaited(response.body.drain<void>().catchError((Object _) {}));
        throw const FormatException('A Deezer recusou o fluxo de áudio.');
      }
      final total = response.length;
      if (total != null && total > maximumBytes) {
        throw const FormatException('O áudio ultrapassou o limite de tamanho.');
      }
      final meter = TransferMeter();
      onProgress?.call(meter.sample(0, total: total));
      final blocks = DeezerBlocks(id);
      // Exclusive creation: never replaces a file already there.
      await target.create(exclusive: true);
      final sink = target.openWrite();
      var received = 0;
      var reported = DateTime.now();
      try {
        await for (final chunk in response.body) {
          await cancellation?.throttle(chunk.length);
          received += chunk.length;
          if (received > maximumBytes) {
            throw const FormatException(
                'O áudio ultrapassou o limite de tamanho.');
          }
          blocks.add(chunk).forEach(sink.add);
          final now = DateTime.now();
          if (now.difference(reported).inMilliseconds >= 250) {
            reported = now;
            onProgress?.call(meter.sample(received, total: total));
          }
        }
        sink.add(blocks.close());
      } finally {
        await sink.close();
      }
      if (total != null && received != total) {
        throw const FormatException('O arquivo recebido está incompleto.');
      }
      onProgress?.call(meter.sample(received, total: total));
      return;
    }
    throw const FormatException('Muitos redirecionamentos na mídia.');
  }

  /// The page's `__DZR_APP_STATE__` object, decoded as exactly one JSON value
  /// (braces inside strings are ordinary text); never evaluated as script.
  static Map<String, dynamic> trackState(String html) {
    final anchor = RegExp(r'window\.__DZR_APP_STATE__\s*=\s*').firstMatch(html);
    final start = anchor == null ? -1 : html.indexOf('{', anchor.end);
    if (anchor == null ||
        start < 0 ||
        html.substring(anchor.end, start).trim().isNotEmpty) {
      throw const FormatException(
          'A Deezer não forneceu os dados de reprodução desta faixa.');
    }
    var depth = 0, inString = false, escaped = false, end = -1;
    for (var i = start; i < html.length; i++) {
      final c = html.codeUnitAt(i);
      if (inString) {
        if (escaped) {
          escaped = false;
        } else if (c == 0x5c) {
          escaped = true;
        } else if (c == 0x22) {
          inString = false;
        }
      } else if (c == 0x22) {
        inString = true;
      } else if (c == 0x7b) {
        depth++;
      } else if (c == 0x7d && --depth == 0) {
        end = i + 1;
        break;
      }
    }
    Object? state;
    try {
      state = end < 0 ? null : jsonDecode(html.substring(start, end));
    } on FormatException {
      state = null;
    }
    final data = state is Map ? state['DATA'] : null;
    if (end < 0 || state == null) {
      throw const FormatException(
          'A Deezer retornou dados de reprodução inválidos.');
    }
    if (data is! Map<String, dynamic>) {
      throw const FormatException('A Deezer não forneceu os dados da faixa.');
    }
    return data;
  }

  static Map<String, dynamic> _json(Uint8List bytes) {
    final Object? value;
    try {
      value = jsonDecode(utf8.decode(bytes));
    } on FormatException {
      throw const FormatException('A Deezer retornou dados inválidos.');
    }
    if (value is! Map<String, dynamic>) {
      throw const FormatException('A Deezer retornou dados inválidos.');
    }
    return value;
  }

  static String _text(Object? value) {
    final text = value == null ? '' : '$value';
    return (text.length > 500 ? text.substring(0, 500) : text)
        .replaceAll('\r', ' ')
        .replaceAll('\n', ' ');
  }
}
