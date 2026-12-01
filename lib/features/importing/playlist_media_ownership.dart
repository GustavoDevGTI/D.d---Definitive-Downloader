import 'package:path/path.dart' as p;
import '../downloads/download_file_name.dart';
import '../library/data/library_repository.dart';
import '../library/domain/models.dart';
import 'local_audio_formats.dart';

/// Verifies the exact saved occurrence before an authorized replacement.
/// Moving the destination must not invalidate files the app already published.
class PlaylistMediaOwnership {
  const PlaylistMediaOwnership(this.repository);
  final LibraryRepository repository;

  bool _historicalName(Collection owner, String directory) {
    final base = safeSegment(owner.outputFolderName);
    final name = p.basename(directory);
    return name == base ||
        name == '$base [${owner.id}]' ||
        RegExp('^${RegExp.escape(base)} \\(([2-9]|[1-9][0-9]+)\\)\$')
            .hasMatch(name);
  }

  /// Sidecars in earlier destinations also need refreshing after replacement.
  Future<Set<String>> directories(Collection owner) =>
      repository.database.run((db) {
        final reserved = db.select(
                'SELECT output_folder FROM collections WHERE id=?',
                [owner.id]).firstOrNull?['output_folder'] as String? ??
            '';
        final result = <String>{
          if (reserved.isNotEmpty && p.isAbsolute(reserved)) reserved
        };
        final rows = db.select(
            '''SELECT h.folder,h.name,h.local_path FROM download_history h
        JOIN tracks t ON t.id=h.track_id AND t.local_path=h.local_path
        WHERE t.collection_id=? AND h.category='music' ''', [owner.id]);
        for (final row in rows) {
          final folder = row['folder'] as String,
              path = row['local_path'] as String;
          if (p.isAbsolute(folder) &&
              p.equals(p.dirname(path), folder) &&
              row['name'] == p.basename(path) &&
              _historicalName(owner, folder)) {
            result.add(folder);
          }
        }
        return result;
      });

  Future<void> verify(Collection owner, Track track, Set<int> replacing) async {
    final path = track.localPath;
    if (track.collectionId != owner.id ||
        !p.isAbsolute(path) ||
        !localAudioExtensions.contains(p.extension(path).toLowerCase())) {
      throw const FormatException(
          'O arquivo antigo está fora da pasta da playlist. Nada foi excluído.');
    }
    final parent = p.dirname(path);
    final evidence = await repository.database.run((db) {
      final current = db.select(
          'SELECT output_folder FROM collections WHERE id=?', [owner.id]);
      final reserved = current.firstOrNull?['output_folder'] as String? ?? '';
      final history = db.select(
          "SELECT folder,name FROM download_history WHERE track_id=? AND local_path=? AND category='music'",
          [track.id, path]);
      final recorded = history.any((row) =>
          p.equals(row['folder'] as String, parent) &&
          row['name'] == p.basename(path));
      final shared = db.select(
          'SELECT id FROM tracks WHERE local_path=? AND id!=?',
          [path, track.id]).any((row) => !replacing.contains(row['id']));
      return (reserved: reserved, recorded: recorded, shared: shared);
    });
    if (!evidence.recorded || evidence.shared) {
      throw const FormatException(
          'O arquivo antigo não é exclusivo desta playlist. Nada foi excluído.');
    }
    // Old folders are accepted only with the exact track/path/history above
    // and a folder name this playlist could have reserved. An arbitrary path
    // or the original of an imported file never becomes a removal target.
    if (!_historicalName(owner, parent) &&
        (evidence.reserved.isEmpty || !p.equals(parent, evidence.reserved))) {
      throw const FormatException(
          'O arquivo antigo está fora da pasta da playlist. Nada foi excluído.');
    }
  }
}
