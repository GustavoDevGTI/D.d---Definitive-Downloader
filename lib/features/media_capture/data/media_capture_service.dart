import '../../audio_capture/domain/audio_capture.dart' show captureUrl;
import '../../audio_capture/domain/capture_login.dart';
import '../../downloads/download_cancellation.dart';
import '../../downloads/transfer_progress.dart';
import '../../matching/music_engine.dart';
import '../domain/media_capture.dart';

class MediaFile {
  const MediaFile(this.path, this.bytes, this.extension,
      {this.width = 0, this.height = 0, this.note = ''});
  final String path, extension;
  final int bytes;

  /// Real resolution of the saved file (0 when unknown).
  final int width, height;
  final String note;
}

/// Finds photos/videos on a page and receives one file, through the engine.
class MediaCaptureService {
  const MediaCaptureService(this.engine);
  final MusicEngine engine;
  static const maxItems = 120;

  Future<MediaPage> analyze(String input,
      {required DownloadCancellation cancellation,
      void Function(String)? onStage,
      List<SessionCookie>? session}) async {
    final url = captureUrl(input).toString();
    final platform = CapturePlatform.forUrl(url);
    final response = await engine.call({
      'operation': 'mediaAnalyze',
      'url': url,
      if (platform != null && session != null)
        'session': session.map((cookie) => cookie.toJson()).toList(),
    }, cancellation: cancellation, onStage: onStage);
    cancellation.check();
    final login = response['loginRequired'];
    if (login != null) {
      // Only the platform of the requested address can ask for its login.
      if (platform == null || CapturePlatform.named(login) != platform) {
        throw const FormatException('A página pediu um login não reconhecido.');
      }
      throw CaptureLoginRequired(platform,
          rejected: session != null && response['sessionRejected'] == true);
    }
    final rows = response['items'];
    final title = response['title'];
    final page = response['pageUrl'];
    if (rows is! List ||
        rows.isEmpty ||
        rows.length > maxItems ||
        title is! String ||
        title.trim().isEmpty ||
        title.length > 160 ||
        page is! String ||
        captureUrl(page).toString() != url) {
      throw const FormatException(
          'A página não retornou uma lista de mídias válida.');
    }
    final items = [
      for (final row in rows)
        capturedMedia(Map<String, dynamic>.from(row as Map),
            pageUrl: url, pageTitle: title.trim())
    ];
    if (items.map((item) => item.id).toSet().length != items.length) {
      throw const FormatException(
          'A página retornou identificadores repetidos.');
    }
    return MediaPage(
        title: title.trim(),
        url: url,
        items: List.unmodifiable(items),
        truncated: response['truncated'] == true);
  }

  Future<MediaFile> download(MediaDownload item, String directory,
      {required DownloadCancellation cancellation,
      void Function(TransferProgress)? onProgress,
      void Function(String)? onStage,
      List<SessionCookie>? session}) async {
    final platform = CapturePlatform.forUrl(item.pageUrl);
    final response = await engine.call({
      'operation': 'mediaDownload',
      'item': item.toEngine(),
      'pageUrl': item.pageUrl,
      'directory': directory,
      'maxHeight': mediaLimits.contains(item.maxHeight) ? item.maxHeight : 0,
      if (platform != null && session != null)
        'session': session.map((cookie) => cookie.toJson()).toList(),
    }, cancellation: cancellation, onProgress: onProgress, onStage: onStage);
    cancellation.check();
    final path = response['path'], bytes = response['bytes'];
    final extension = response['extension'];
    if (path is! String ||
        bytes is! int ||
        bytes < 100 ||
        extension is! String ||
        !RegExp(r'^[a-z0-9]{2,5}$').hasMatch(extension)) {
      throw const FormatException('O motor não entregou um arquivo válido.');
    }
    int size(Object? value) =>
        value is int && value >= 0 && value <= 100000 ? value : 0;
    final note = response['note'];
    return MediaFile(path, bytes, extension,
        width: size(response['width']),
        height: size(response['height']),
        note: note is String && note.length <= 300 ? note : '');
  }
}
