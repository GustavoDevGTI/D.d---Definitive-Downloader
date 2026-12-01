import 'dart:io';
import 'package:path/path.dart' as p;
import '../library/domain/models.dart';
import 'music_engine.dart';

/// Playable audio of a YouTube, YouTube Music or SoundCloud song, prepared by
/// the engine for "Ouvir". Nothing goes to the library or Downloads.
///
/// The platform's address expires, so it is asked again each time. Neither
/// Android's MediaPlayer nor the Windows audio player reads SoundCloud's
/// segmented stream (fragmented-MP4 HLS), so the engine joins it into a
/// temporary file in [temporary], deleted on the next listen.
class MusicStream {
  MusicStream(this.engine, {this.temporary});
  final MusicEngine engine;
  final Future<Directory> Function()? temporary;
  Directory? _last;
  bool _swept = false;

  static bool supports(SourceKind kind) =>
      kind == SourceKind.youtube ||
      kind == SourceKind.youtubeMusic ||
      kind == SourceKind.soundcloud;

  Future<Uri?> url(Candidate candidate) async {
    if (!supports(candidate.kind) || !engine.available) return null;
    final local = temporary != null && candidate.kind == SourceKind.soundcloud;
    Directory? folder;
    if (local) {
      await _forget();
      folder = _last = await (await temporary!()).createTemp('dd-listen-');
    }
    final response = await engine.call({
      'operation': 'streamUrl',
      'kind': candidate.kind.name,
      'pageUrl': candidate.pageUrl,
      if (folder != null) 'directory': folder.path,
    });
    final path = response['path'];
    if (folder != null && path is String) {
      final file = File(path);
      // Android names the same folder /data/user/0 and /data/data: compare
      // the resolved paths.
      if (!await file.exists() ||
          !p.isWithin(await folder.resolveSymbolicLinks(),
              await file.resolveSymbolicLinks())) {
        throw const FormatException('O áudio preparado é inválido.');
      }
      return Uri.file(file.path);
    }
    final value = response['url'];
    final url =
        value is String && value.length <= 8192 ? Uri.tryParse(value) : null;
    if (url == null ||
        url.scheme != 'https' ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      throw const FormatException(
          'A plataforma não entregou um áudio que o app consiga tocar.');
    }
    return url;
  }

  /// Deletes the previous temporary copy, and on first use any copy left by
  /// a closed app (only `dd-listen-*` folders this class creates).
  Future<void> _forget() async {
    final last = _last;
    _last = null;
    try {
      if (last != null && await last.exists()) {
        await last.delete(recursive: true);
      }
      if (!_swept) {
        _swept = true;
        final root = await temporary!();
        await for (final entry in root.list(followLinks: false)) {
          if (entry is Directory &&
              p.basename(entry.path).startsWith('dd-listen-')) {
            await entry.delete(recursive: true);
          }
        }
      }
    } catch (_) {/* The system clears its cache folder later. */}
  }
}
