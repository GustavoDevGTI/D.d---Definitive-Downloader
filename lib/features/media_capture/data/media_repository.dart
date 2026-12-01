import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart';
import '../../../core/storage/database.dart';
import '../domain/media_capture.dart';

/// Media playlists and the queue of captured photos/videos.
class MediaRepository {
  const MediaRepository(this.database);
  final AppDatabase database;
  static const listLimit = 2000;
  static const rootPreference = 'media_output_root';

  /// Downloads interrupted by closing the app can be started again.
  Future<void> recover() => database.run((db) => db.execute(
      "UPDATE media_downloads SET status='stopped', error='Interrompido ao fechar o app; pronto para reiniciar.' "
      "WHERE status='downloading'"));

  Future<String?> preference(String key) => database.run((db) {
        final rows =
            db.select('SELECT value FROM preferences WHERE key=?', [key]);
        return rows.isEmpty ? null : rows.first['value'] as String;
      });

  Future<void> setPreference(String key, String? value) =>
      database.run((db) => value == null
          ? db.execute('DELETE FROM preferences WHERE key=?', [key])
          : db.execute(
              'INSERT INTO preferences(key,value) VALUES(?,?) ON CONFLICT(key) DO UPDATE SET value=excluded.value',
              [key, value]));

  /// Media playlists with their counts, by name.
  Future<List<MediaPlaylist>> playlists() => database.run((db) => db
      .select('''SELECT m.*,
          COUNT(d.id) AS item_count,
          COALESCE(SUM(d.status='completed'),0) AS completed_count,
          COALESCE(SUM(d.kind='image'),0) AS photo_count,
          COALESCE(SUM(CASE WHEN d.status='completed' THEN d.bytes END),0) AS saved_bytes,
          COALESCE(SUM(d.status IN ('queued','downloading')),0) AS active_count
        FROM media_playlists m LEFT JOIN media_downloads d ON d.playlist_id=m.id
        GROUP BY m.id ORDER BY m.name COLLATE NOCASE,m.id LIMIT 500''')
      .map(_playlist)
      .toList());

  /// Media downloaded or queued without a playlist.
  Future<int> looseCount() => database.run((db) => db
      .select(
          'SELECT COUNT(*) AS n FROM media_downloads WHERE playlist_id IS NULL')
      .first['n'] as int);

  /// Items of one playlist, or without a playlist, in the order added.
  Future<List<MediaDownload>> playlistItems(int? playlistId) =>
      database.run((db) => db
          .select('''SELECT d.*,m.name AS playlist_name,m.theme_color
        FROM media_downloads d LEFT JOIN media_playlists m ON m.id=d.playlist_id
        WHERE ${playlistId == null ? 'd.playlist_id IS NULL' : 'd.playlist_id=?'}
        ORDER BY d.id LIMIT $listLimit''', [if (playlistId != null) playlistId])
          .map(_download)
          .toList());

  static String _name(String name) {
    final clean = name.trim();
    if (clean.isEmpty || clean.length > 120) {
      throw const FormatException(
          'Dê um nome de 1 a 120 caracteres à playlist.');
    }
    return clean;
  }

  /// Renames and recolors; the folder and the files stay as they are.
  Future<void> editPlaylist(int id, String name, int color) =>
      database.run((db) {
        final clean = _name(name);
        if (color < 0 || color > 0xFFFFFF) {
          throw const FormatException('Cor inválida.');
        }
        final taken = db.select(
            'SELECT 1 FROM media_playlists WHERE theme_color=? AND id!=?',
            [color, id]);
        if (taken.isNotEmpty) {
          throw const FormatException(
              'Outra playlist de mídias já usa essa cor.');
        }
        db.execute('UPDATE media_playlists SET name=?,theme_color=? WHERE id=?',
            [clean, color, id]);
        if (db.updatedRows == 0) {
          throw const FormatException('A playlist não existe mais.');
        }
      });

  /// New folder for what comes next. Saved files stay where they are;
  /// items not started yet follow the playlist to the new folder.
  Future<int> movePlaylistFolder(int id, String folder) => database.run((db) {
        db.execute('BEGIN IMMEDIATE');
        try {
          final busy = db.select(
              "SELECT 1 FROM media_downloads WHERE playlist_id=? AND status='downloading'",
              [id]);
          if (busy.isNotEmpty) {
            throw const FormatException(
                'Aguarde o download desta playlist terminar ou pare a fila para trocar a pasta.');
          }
          db.execute(
              'UPDATE media_playlists SET output_root=?,output_folder=? WHERE id=?',
              [p.dirname(folder), p.basename(folder), id]);
          if (db.updatedRows == 0) {
            throw const FormatException('A playlist não existe mais.');
          }
          db.execute(
              "UPDATE media_downloads SET folder=? WHERE playlist_id=? AND status IN ('queued','failed','stopped') AND local_path=''",
              [folder, id]);
          final moved = db.updatedRows;
          db.execute('COMMIT');
          return moved;
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      });

  /// Deletes the playlist only: its media stay in Downloads without a
  /// playlist and the files stay in the folders.
  Future<void> deletePlaylist(int id) => database.run((db) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              'UPDATE media_downloads SET playlist_id=NULL WHERE playlist_id=?',
              [id]);
          db.execute('DELETE FROM media_playlists WHERE id=?', [id]);
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      });

  /// Moves media to [playlist] (or out of playlists). Saved files stay where
  /// they are; items not started yet go to the new playlist's folder.
  Future<int> assign(List<int> ids, MediaPlaylist? playlist) =>
      database.run((db) {
        if (ids.isEmpty || ids.length > listLimit) return 0;
        db.execute('BEGIN IMMEDIATE');
        try {
          var count = 0;
          for (final id in ids) {
            db.execute(
                "UPDATE media_downloads SET playlist_id=? WHERE id=? AND status!='downloading'",
                [playlist?.id, id]);
            count += db.updatedRows;
            if (playlist != null) {
              db.execute(
                  "UPDATE media_downloads SET folder=? WHERE id=? AND status IN ('queued','failed','stopped') AND local_path=''",
                  [playlist.folder, id]);
            }
          }
          db.execute('COMMIT');
          return count;
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      });

  /// Folders already promised to a media playlist or queued download.
  Future<Set<String>> usedFolders() => database.run((db) => {
        for (final row in db.select(
            "SELECT output_root,output_folder FROM media_playlists WHERE output_folder!=''"))
          p.join(row['output_root'] as String, row['output_folder'] as String),
        for (final row
            in db.select('SELECT DISTINCT folder FROM media_downloads'))
          row['folder'] as String,
      });

  Future<MediaPlaylist> createPlaylist(String name, String folder,
          {int? color}) =>
      database.run((db) {
        final clean = _name(name);
        db.execute('BEGIN IMMEDIATE');
        try {
          final used = {
            for (final row
                in db.select('SELECT theme_color FROM media_playlists'))
              row['theme_color'] as int
          };
          if (color != null && used.contains(color)) {
            throw const FormatException(
                'Outra playlist de mídias já usa essa cor.');
          }
          db.execute(
              'INSERT INTO media_playlists(name,theme_color,output_root,output_folder) VALUES(?,?,?,?)',
              [
                clean,
                color ?? mediaPlaylistColor(used),
                p.dirname(folder),
                p.basename(folder)
              ]);
          final row = db.select('SELECT * FROM media_playlists WHERE id=?',
              [db.lastInsertRowId]).single;
          db.execute('COMMIT');
          return _playlist(row);
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      });

  /// Inserts the drafts in order. Returns how many were queued.
  Future<int> enqueue(List<MediaDraft> drafts) => database.run((db) {
        if (drafts.isEmpty || drafts.length > 500) {
          throw const FormatException('Escolha de 1 a 500 mídias por vez.');
        }
        db.execute('BEGIN IMMEDIATE');
        try {
          final insert = db.prepare('''INSERT INTO media_downloads(
            playlist_id,kind,via,source_id,title,page_url,media_url,entry,
            width,height,duration_ms,folder,max_height)
            VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)''');
          try {
            for (final draft in drafts) {
              final media = draft.media;
              insert.execute([
                draft.playlistId,
                media.kind.name,
                media.via.name,
                media.id,
                media.title,
                media.pageUrl,
                media.url,
                media.entry,
                media.width,
                media.height,
                media.durationMs,
                draft.folder,
                mediaLimits.contains(draft.maxHeight) ? draft.maxHeight : 0,
              ]);
            }
          } finally {
            insert.dispose();
          }
          db.execute('COMMIT');
          return drafts.length;
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      });

  Future<List<MediaDownload>> downloads() => database
      .run((db) => db.select('''SELECT d.*,m.name AS playlist_name,m.theme_color
        FROM media_downloads d LEFT JOIN media_playlists m ON m.id=d.playlist_id
        ORDER BY d.id DESC LIMIT $listLimit''').map(_download).toList());

  /// Claims the oldest queued item for the worker.
  Future<MediaDownload?> claimNext() => database.run((db) {
        db.execute('BEGIN IMMEDIATE');
        try {
          final rows =
              db.select('''SELECT d.*,m.name AS playlist_name,m.theme_color
            FROM media_downloads d LEFT JOIN media_playlists m ON m.id=d.playlist_id
            WHERE d.status='queued' ORDER BY d.id LIMIT 1''');
          if (rows.isEmpty) {
            db.execute('COMMIT');
            return null;
          }
          db.execute(
              "UPDATE media_downloads SET status='downloading',error='' WHERE id=?",
              [rows.single['id']]);
          db.execute('COMMIT');
          return _download(rows.single);
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      });

  /// Marks the file as saved and records it in the Files history.
  Future<void> complete(MediaDownload item, String path, int bytes,
          {int width = 0, int height = 0, String note = ''}) =>
      database.run((db) {
        db.execute('BEGIN IMMEDIATE');
        try {
          // The real resolution of the saved file replaces the page's guess.
          db.execute(
              '''UPDATE media_downloads SET status='completed',error='',local_path=?,bytes=?,
              note=?,width=CASE WHEN ?>0 THEN ? ELSE width END,
              height=CASE WHEN ?>0 THEN ? ELSE height END,
              completed_at=CURRENT_TIMESTAMP WHERE id=?''',
              [
                path,
                bytes,
                note.length > 300 ? note.substring(0, 300) : note,
                width,
                width,
                height,
                height,
                item.id
              ]);
          db.execute(
              '''INSERT OR IGNORE INTO download_history(track_id,category,name,local_path,folder,source,duration_ms)
              VALUES(NULL,'media',?,?,?,?,?)''',
              [
                p.basename(path),
                path,
                p.dirname(path),
                item.host,
                item.durationMs > 0 ? item.durationMs : null
              ]);
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      });

  Future<void> finish(int id, MediaDownloadStatus status, String error) =>
      database.run((db) => db.execute(
              'UPDATE media_downloads SET status=?,error=? WHERE id=?', [
            status.name,
            error.length > 300 ? error.substring(0, 300) : error,
            id
          ]));

  /// Puts failed or stopped items back in the queue.
  Future<int> requeue(List<int> ids) => database.run((db) {
        var count = 0;
        for (final id in ids) {
          db.execute(
              "UPDATE media_downloads SET status='queued',error='' WHERE id=? AND status IN ('failed','stopped')",
              [id]);
          count += db.updatedRows;
        }
        return count;
      });

  /// Stops queued items that have not started.
  Future<void> stopQueued() => database.run((db) => db.execute(
      "UPDATE media_downloads SET status='stopped',error='' WHERE status='queued'"));

  /// Removes records only; saved files stay where they are.
  Future<int> remove(List<int> ids) => database.run((db) {
        var count = 0;
        for (final id in ids) {
          db.execute(
              "DELETE FROM media_downloads WHERE id=? AND status!='downloading'",
              [id]);
          count += db.updatedRows;
        }
        return count;
      });

  static int _count(Row row, String key) =>
      row.containsKey(key) ? (row[key] as int? ?? 0) : 0;

  static MediaPlaylist _playlist(Row row) => MediaPlaylist(
      id: row['id'] as int,
      name: row['name'] as String,
      color: row['theme_color'] as int,
      folder:
          p.join(row['output_root'] as String, row['output_folder'] as String),
      count: _count(row, 'item_count'),
      completed: _count(row, 'completed_count'),
      photos: _count(row, 'photo_count'),
      bytes: _count(row, 'saved_bytes'),
      active: _count(row, 'active_count'));

  static DateTime? _date(Object? value) => value is String
      ? DateTime.tryParse('${value.replaceFirst(' ', 'T')}Z')?.toLocal()
      : null;

  static MediaDownload _download(Row row) => MediaDownload(
      id: row['id'] as int,
      playlistId: row['playlist_id'] as int?,
      playlistName: row['playlist_name'] as String? ?? '',
      playlistColor: row['theme_color'] as int?,
      kind: MediaKind.values.byName(row['kind'] as String),
      via: MediaVia.values.byName(row['via'] as String),
      sourceId: row['source_id'] as String,
      title: row['title'] as String,
      pageUrl: row['page_url'] as String,
      mediaUrl: row['media_url'] as String,
      entry: row['entry'] as String,
      width: row['width'] as int,
      height: row['height'] as int,
      durationMs: row['duration_ms'] as int,
      folder: row['folder'] as String,
      localPath: row['local_path'] as String,
      status: MediaDownloadStatus.values.byName(row['status'] as String),
      error: row['error'] as String,
      bytes: row['bytes'] as int?,
      maxHeight: row['max_height'] as int? ?? 0,
      note: row['note'] as String? ?? '',
      createdAt: _date(row['created_at']),
      completedAt: _date(row['completed_at']));
}
