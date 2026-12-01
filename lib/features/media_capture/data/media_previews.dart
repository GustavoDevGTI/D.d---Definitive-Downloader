import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter/painting.dart';
import '../../../core/network/bounded_http.dart';

/// Thumbnails of found media: bounded downloads, a few at a time, kept in a
/// small memory cache. Failures show the media icon instead.
class MediaPreviews {
  /// A saved photo, decoded small for the thumbnail of Coleções.
  static ImageProvider localPhoto(String path, {int width = 128}) =>
      ResizeImage(FileImage(File(path)), width: width);

  MediaPreviews({BoundedHttp http = const BoundedHttp()}) : _http = http;
  final BoundedHttp _http;
  static const _maximumBytes = 3 * 1024 * 1024;
  static const _cacheSize = 120;
  static const _parallel = 4;
  final _cache = <String, Future<Uint8List?>>{};
  int _running = 0;
  final _waiting = Queue<Completer<void>>();

  /// [pageUrl] is the page where the media was found: internal addresses
  /// are shown only when they are on that same host.
  Future<Uint8List?> load(String url, {String pageUrl = ''}) {
    if (url.isEmpty) return Future.value(null);
    final cached = _cache.remove(url);
    if (cached != null) {
      _cache[url] = cached;
      return cached;
    }
    final future = _fetch(url, Uri.tryParse(pageUrl)?.host ?? '');
    _cache[url] = future;
    while (_cache.length > _cacheSize) {
      _cache.remove(_cache.keys.first);
    }
    return future;
  }

  Future<Uint8List?> _fetch(String url, String pageHost) async {
    final uri = Uri.tryParse(url);
    if (uri == null || !const ['http', 'https'].contains(uri.scheme)) {
      return null;
    }
    if (uri.host != pageHost && await _internal(uri.host)) return null;
    if (_running >= _parallel) {
      final turn = Completer<void>();
      _waiting.add(turn);
      await turn.future;
    }
    _running++;
    try {
      return await _http
          .bytes(uri, maximumBytes: _maximumBytes)
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      return null;
    } finally {
      _running--;
      if (_waiting.isNotEmpty) _waiting.removeFirst().complete();
    }
  }

  static Future<bool> _internal(String host) async {
    try {
      final addresses = await InternetAddress.lookup(host)
          .timeout(const Duration(seconds: 5));
      return addresses.any(_private);
    } catch (_) {
      return true;
    }
  }

  static bool _private(InternetAddress address) {
    if (address.isLoopback || address.isLinkLocal || address.isMulticast) {
      return true;
    }
    final b = address.rawAddress;
    if (address.type == InternetAddressType.IPv4) {
      return b[0] == 10 ||
          b[0] == 0 ||
          (b[0] == 172 && b[1] >= 16 && b[1] <= 31) ||
          (b[0] == 192 && b[1] == 168) ||
          (b[0] == 100 && b[1] >= 64 && b[1] <= 127);
    }
    return (b[0] & 0xfe) == 0xfc;
  }
}
