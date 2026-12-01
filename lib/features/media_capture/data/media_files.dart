import 'dart:io';
import 'package:path/path.dart' as p;
import '../../downloads/download_file_name.dart';

/// Disk side of media capture: temporary folders and publication without
/// overwriting anything that already exists.
class MediaFiles {
  const MediaFiles();

  /// Android keeps media in the app's media folder in this version.
  static bool get choosesFolder => !Platform.isAndroid;

  /// Hidden temporary folder inside the destination, like the music
  /// downloads: Android only lets the engine write in the app's own folders,
  /// and the final step stays a rename on the same volume.
  Future<Directory> staging(String folder) async {
    final destination = Directory(folder);
    await destination.create(recursive: true);
    return destination.createTemp('.dd-media-');
  }

  Future<void> discard(Directory directory) async {
    try {
      if (await directory.exists()) await directory.delete(recursive: true);
    } catch (_) {/* The system cleans its temporary folder later. */}
  }

  Future<bool> exists(String path) async =>
      await FileSystemEntity.type(path, followLinks: false) !=
      FileSystemEntityType.notFound;

  /// `<root>/<name>`, or `<name> (2)`, `(3)`... when that folder already
  /// exists on disk or was promised to other downloads.
  Future<String> reserveFolder(
      String root, String name, Set<String> promised) async {
    final base = safeSegment(name);
    for (var n = 1; n < 1000; n++) {
      final folder = p.join(root, n == 1 ? base : '$base ($n)');
      if (!promised.contains(folder) && !await exists(folder)) return folder;
    }
    throw const FormatException('Não há um nome de pasta livre neste local.');
  }

  /// Moves the received file to [folder] as `<title>.<extension>`, adding
  /// ` (2)`, ` (3)`... instead of replacing an existing file.
  Future<String> publish(
      String received, String folder, String title, String extension) async {
    await Directory(folder).create(recursive: true);
    final base = safeSegment(title);
    for (var n = 1; n < 1000; n++) {
      final target =
          p.join(folder, '${n == 1 ? base : '$base ($n)'}.$extension');
      if (await exists(target)) continue;
      final source = File(received);
      try {
        await source.rename(target);
      } on FileSystemException {
        // Another volume: copy, then remove the temporary file.
        if (await exists(target)) continue;
        await source.copy(target);
        await source.delete();
      }
      return target;
    }
    throw const FormatException('Não há um nome de arquivo livre nesta pasta.');
  }
}
