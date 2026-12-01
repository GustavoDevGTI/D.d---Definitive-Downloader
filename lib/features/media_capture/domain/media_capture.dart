import '../../audio_capture/domain/audio_capture.dart' show captureUrl;

enum MediaKind { image, video }

enum MediaVia { direct, extractor }

enum MediaDownloadStatus { queued, downloading, completed, failed, stopped }

/// Resolution limits offered to reduce a download, from 4K to 144p
/// (16:9 equivalent height). 0 keeps the original.
const mediaLimits = [2160, 1440, 1080, 720, 480, 360, 240, 144];
const _tiers = [4320, 2160, 1440, 1080, 720, 480, 360, 240, 144];

/// 16:9 equivalent height: 1920×800 and 1080×1920 both count as 1080.
int mediaEquivalent(int width, int height) {
  if (width <= 0 || height <= 0) return width > height ? width : height;
  final short = width < height ? width : height;
  final long = width < height ? height : width;
  final wide = (long * 9 / 16).round();
  return short > wide ? short : wide;
}

int mediaTier(int value) {
  for (final step in _tiers) {
    if (value >= step * .92) return step;
  }
  return value;
}

String mediaLimitLabel(int value) => switch (value) {
      0 => 'Original',
      4320 => '8K',
      2160 => '4K',
      _ => '${value}p',
    };

/// "4K", "1080p", "720p"… from the pixels; empty when unknown.
String mediaResolutionLabel(int width, int height) {
  final value = mediaEquivalent(width, height);
  return value < 100 ? '' : mediaLimitLabel(mediaTier(value));
}

/// One resolution the platform offers for a video, with its estimated size.
class MediaQuality {
  const MediaQuality(this.height, this.bytes);
  final int height, bytes;
}

/// What a download at [limit] gives: the resolution and, when the platform
/// says, the estimated size. [reduced] means the app converts the file.
class MediaPlan {
  const MediaPlan(this.height, {this.bytes = 0, this.reduced = false});
  final int height, bytes;
  final bool reduced;
}

/// A photo or video found on an analyzed page. Nothing is saved yet.
class CapturedMedia {
  const CapturedMedia(
      {required this.id,
      required this.kind,
      required this.via,
      required this.url,
      required this.title,
      required this.pageUrl,
      required this.pageTitle,
      this.entry = '',
      this.thumbnail = '',
      this.width = 0,
      this.height = 0,
      this.durationMs = 0,
      this.extension = '',
      this.qualities = const []});
  final String id, url, title, pageUrl, pageTitle, entry, thumbnail, extension;
  final MediaKind kind;
  final MediaVia via;
  final int width, height, durationMs;

  /// Resolutions the platform offers (extractor videos), largest first.
  final List<MediaQuality> qualities;

  int get resolution {
    final own = mediaEquivalent(width, height);
    if (own >= 100) return mediaTier(own);
    return qualities.isEmpty ? 0 : qualities.first.height;
  }

  /// Resolution and size a download limited to [limit] gives.
  MediaPlan plan(int limit) {
    if (via == MediaVia.extractor && qualities.isNotEmpty) {
      final fits = qualities.where((q) => limit == 0 || q.height <= limit);
      final chosen = fits.isEmpty ? qualities.last : fits.first;
      return MediaPlan(chosen.height, bytes: chosen.bytes);
    }
    final own = resolution;
    if (limit > 0 && own > limit) return MediaPlan(limit, reduced: true);
    return MediaPlan(own);
  }

  /// Address shown as the preview: the photo itself or the video thumbnail.
  String get preview => kind == MediaKind.image ? url : thumbnail;

  Map<String, Object> toEngine() => {
        'kind': kind.name,
        'via': via.name,
        'url': url,
        if (entry.isNotEmpty) 'entry': entry,
      };
}

/// Media found on one page.
class MediaPage {
  const MediaPage(
      {required this.title,
      required this.url,
      required this.items,
      this.truncated = false});
  final String title, url;
  final List<CapturedMedia> items;
  final bool truncated;
}

class MediaPlaylist {
  const MediaPlaylist(
      {required this.id,
      required this.name,
      required this.color,
      required this.folder,
      this.count = 0,
      this.completed = 0,
      this.photos = 0,
      this.bytes = 0,
      this.active = 0});
  final int id, color;
  final String name;

  /// Items in the playlist, saved ones, photos, saved size and items queued
  /// or downloading.
  final int count, completed, photos, bytes, active;
  int get videos => count - photos;

  /// Absolute folder that receives this playlist's files.
  final String folder;
}

/// A media item queued or downloaded, with its own destination folder.
class MediaDownload {
  const MediaDownload(
      {required this.id,
      required this.kind,
      required this.via,
      required this.sourceId,
      required this.title,
      required this.pageUrl,
      required this.mediaUrl,
      required this.folder,
      required this.status,
      this.entry = '',
      this.playlistId,
      this.playlistName = '',
      this.playlistColor,
      this.width = 0,
      this.height = 0,
      this.durationMs = 0,
      this.localPath = '',
      this.error = '',
      this.bytes,
      this.maxHeight = 0,
      this.note = '',
      this.createdAt,
      this.completedAt});
  final int id, width, height, durationMs;

  /// Resolution limit chosen for this download; 0 keeps the original.
  final int maxHeight;

  /// Information about a finished download, such as a kept resolution.
  final String note;
  final int? playlistId, playlistColor, bytes;
  final MediaKind kind;
  final MediaVia via;
  final MediaDownloadStatus status;
  final String sourceId, title, pageUrl, mediaUrl, entry, folder, localPath;
  final String playlistName, error;
  final DateTime? createdAt, completedAt;

  String get host => Uri.tryParse(pageUrl)?.host ?? '';
  bool get finished =>
      status == MediaDownloadStatus.completed ||
      status == MediaDownloadStatus.failed ||
      status == MediaDownloadStatus.stopped;
  bool get retryable =>
      status == MediaDownloadStatus.failed ||
      status == MediaDownloadStatus.stopped;

  Map<String, Object> toEngine() => {
        'kind': kind.name,
        'via': via.name,
        'url': mediaUrl,
        if (entry.isNotEmpty) 'entry': entry,
      };
}

/// What goes into the queue: one media and the folder chosen for it.
class MediaDraft {
  const MediaDraft(this.media, this.folder,
      {this.playlistId, this.maxHeight = 0});
  final CapturedMedia media;
  final String folder;
  final int? playlistId;
  final int maxHeight;
}

String _text(Map<String, dynamic> row, String key, int maximum,
    {bool required = false}) {
  final value = row[key] ?? '';
  if (value is! String ||
      value.length > maximum ||
      RegExp(r'[\x00-\x1f]').hasMatch(value) ||
      (required && value.trim().isEmpty)) {
    throw const FormatException('A página retornou uma mídia inválida.');
  }
  return value;
}

int _number(Map<String, dynamic> row, String key, int maximum) {
  final value = row[key] ?? 0;
  if (value is! int || value < 0 || value > maximum) {
    throw const FormatException('A página retornou uma mídia inválida.');
  }
  return value;
}

/// Validates one item answered by the engine for [page].
CapturedMedia capturedMedia(Map<String, dynamic> row,
    {required String pageUrl, required String pageTitle}) {
  final id = _text(row, 'id', 64);
  final kind = MediaKind.values.where((value) => value.name == row['kind']);
  final via = MediaVia.values.where((value) => value.name == row['via']);
  if (!RegExp(r'^[a-f0-9]{64}$').hasMatch(id) || kind.isEmpty || via.isEmpty) {
    throw const FormatException('A página retornou uma mídia inválida.');
  }
  if (via.single == MediaVia.extractor && kind.single != MediaKind.video) {
    throw const FormatException('A página retornou uma mídia inválida.');
  }
  final thumbnail = _text(row, 'thumb', 1500);
  if (thumbnail.isNotEmpty && Uri.tryParse(thumbnail)?.scheme != 'https') {
    throw const FormatException('A página retornou uma mídia inválida.');
  }
  final extension = _text(row, 'ext', 8).toLowerCase();
  final qualities = <MediaQuality>[];
  final offered = row['q'];
  if (offered != null) {
    if (offered is! List || offered.length > 9) {
      throw const FormatException('A página retornou uma mídia inválida.');
    }
    for (final entry in offered) {
      if (entry is! List ||
          entry.length != 2 ||
          entry[0] is! int ||
          entry[1] is! int ||
          !_tiers.contains(entry[0]) ||
          (entry[1] as int) < 0 ||
          (entry[1] as int) > 1 << 40) {
        throw const FormatException('A página retornou uma mídia inválida.');
      }
      qualities.add(MediaQuality(entry[0] as int, entry[1] as int));
    }
  }
  return CapturedMedia(
      id: id,
      kind: kind.single,
      via: via.single,
      url: captureUrl(_text(row, 'url', 2048, required: true)).toString(),
      title: _text(row, 'title', 400, required: true).trim(),
      entry: _text(row, 'entry', 200),
      thumbnail: thumbnail,
      width: _number(row, 'w', 100000),
      height: _number(row, 'h', 100000),
      durationMs: _number(row, 'ms', const Duration(hours: 24).inMilliseconds),
      extension:
          RegExp(r'^[a-z0-9]{0,8}$').hasMatch(extension) ? extension : '',
      qualities: List.unmodifiable(qualities),
      pageUrl: pageUrl,
      pageTitle: pageTitle);
}

/// First link of each line or word in a copied text, in order, without repeats.
List<Uri> linksIn(String text, {int maximum = 50}) {
  final found = <Uri>[];
  final seen = <String>{};
  for (final match in RegExp(r'''https?://[^\s<>"']+''').allMatches(text)) {
    var value = match.group(0)!;
    value = value.replaceAll(RegExp(r'[).,;:!?\]]+$'), '');
    try {
      final uri = captureUrl(value);
      if (seen.add(uri.toString())) found.add(uri);
    } on FormatException {
      continue;
    }
    if (found.length == maximum) break;
  }
  return found;
}

/// Picks a color not used by another media playlist, from the same palette
/// as the music playlists.
int mediaPlaylistColor(Set<int> used) {
  const palette = [
    0xC9345B,
    0x287DAB,
    0x40864D,
    0xA65C25,
    0x7653A8,
    0x007F78,
    0xAF452F,
    0x565FA9,
    0x727D28,
    0xA04583,
    0x407F98,
    0x876127,
  ];
  for (final color in palette) {
    if (!used.contains(color)) return color;
  }
  var color = 0xC9345B;
  while (used.contains(color)) {
    color = (color + 0x9E3779) & 0xFFFFFF;
  }
  return color;
}

String formatMediaBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1).replaceAll('.', ',')} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2).replaceAll('.', ',')} GB';
}
