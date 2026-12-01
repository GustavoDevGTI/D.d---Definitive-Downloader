import 'dart:io';
import 'dart:isolate';
import 'package:sqlite3/sqlite3.dart';
import 'transaction_cleanup.dart';
export 'transaction_cleanup.dart' show rollbackAfterFailure;

class AppDatabase {
  const AppDatabase(this.path);
  final String path;

  Future<T> run<T>(T Function(Database database) action) {
    final filePath = path;
    return Isolate.run(() {
      // package:sqlite3 prefers the SQLite shipped with the app on Windows.
      // Do not force the OS copy, whose capabilities vary across computers.
      final db = sqlite3.open(filePath);
      try {
        db.execute('PRAGMA foreign_keys = ON');
        db.execute('PRAGMA busy_timeout = 5000');
        return action(db);
      } finally {
        db.dispose();
      }
    });
  }

  Future<void> initialize() async {
    await File(path).parent.create(recursive: true);
    await run((db) {
      final version =
          db.select('PRAGMA user_version').first.values.first as int;
      if (version > 20) {
        throw StateError('Este banco foi criado por uma versão mais recente.');
      }
      if (version == 0) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute('''CREATE TABLE collections (
            id INTEGER PRIMARY KEY, name TEXT NOT NULL, source TEXT NOT NULL,
            source_url TEXT NOT NULL, partial INTEGER NOT NULL DEFAULT 0,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)''');
          db.execute('''CREATE TABLE tracks (
            id INTEGER PRIMARY KEY, collection_id INTEGER NOT NULL REFERENCES collections(id) ON DELETE CASCADE,
            position INTEGER NOT NULL, title TEXT NOT NULL, artist TEXT NOT NULL,
            album TEXT NOT NULL DEFAULT '', duration_ms INTEGER, isrc TEXT NOT NULL DEFAULT '',
            cover_url TEXT NOT NULL DEFAULT '', source_url TEXT NOT NULL DEFAULT '',
            media_url TEXT NOT NULL DEFAULT '', source_kind TEXT NOT NULL DEFAULT 'none',
            status TEXT NOT NULL DEFAULT 'pending', selected INTEGER NOT NULL DEFAULT 0,
            local_path TEXT NOT NULL DEFAULT '', error TEXT NOT NULL DEFAULT '',
            resolved_title TEXT NOT NULL DEFAULT '', resolved_artist TEXT NOT NULL DEFAULT '',
            UNIQUE(collection_id, position))''');
          db.execute(
              'CREATE INDEX tracks_collection_position ON tracks(collection_id, position)');
          db.execute(
              'CREATE INDEX tracks_queue ON tracks(collection_id, selected, status, position)');
          db.execute(
              'CREATE TABLE preferences (key TEXT PRIMARY KEY, value TEXT NOT NULL)');
          db.execute('PRAGMA user_version = 1');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 1) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              "ALTER TABLE tracks ADD COLUMN resolved_album TEXT NOT NULL DEFAULT ''");
          db.execute(
              'ALTER TABLE tracks ADD COLUMN resolved_duration_ms INTEGER');
          db.execute('PRAGMA user_version = 2');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 2) {
        db.execute('BEGIN IMMEDIATE');
        try {
          // Only app-generated demo labels change; imported music stays intact.
          db.execute("""UPDATE tracks SET artist='Laboratório D.d'
            WHERE source_kind='localExample' AND artist='Laboratório Trama'
              AND media_url='asset:assets/demo/tone.mp3'""");
          db.execute('PRAGMA user_version = 3');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 3) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute('ALTER TABLE tracks ADD COLUMN explicit INTEGER');
          db.execute(
              "ALTER TABLE tracks ADD COLUMN resolved_cover_url TEXT NOT NULL DEFAULT ''");
          db.execute('''CREATE TABLE music_candidates (
            track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
            ordinal INTEGER NOT NULL, kind TEXT NOT NULL, title TEXT NOT NULL,
            artist TEXT NOT NULL, album TEXT NOT NULL, duration_ms INTEGER NOT NULL,
            page_url TEXT NOT NULL, cover_url TEXT NOT NULL, isrc TEXT NOT NULL,
            recording_type TEXT NOT NULL, explicit INTEGER,
            PRIMARY KEY(track_id,ordinal))''');
          db.execute('PRAGMA user_version = 4');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 4) {
        db.execute('BEGIN IMMEDIATE');
        try {
          // Last result per provider and occurrence; never store request/session data.
          db.execute('''CREATE TABLE music_source_attempts (
            track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
            provider TEXT NOT NULL, succeeded INTEGER NOT NULL,
            message TEXT NOT NULL, updated_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
            PRIMARY KEY(track_id,provider))''');
          db.execute('PRAGMA user_version = 5');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 5) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              "ALTER TABLE tracks ADD COLUMN match_status TEXT NOT NULL DEFAULT 'pending'");
          db.execute(
              "ALTER TABLE tracks ADD COLUMN manual_url TEXT NOT NULL DEFAULT ''");
          db.execute(
              "ALTER TABLE tracks ADD COLUMN manual_mode TEXT NOT NULL DEFAULT 'originalAudio'");
          db.execute(
              'ALTER TABLE tracks ADD COLUMN queue_hidden INTEGER NOT NULL DEFAULT 0');
          db.execute(
              "UPDATE tracks SET match_status=CASE WHEN source_kind='none' THEN 'pending' WHEN source_kind='directMp3' THEN 'manual' ELSE 'confirmed' END");
          db.execute(
              "UPDATE tracks SET manual_url=media_url WHERE source_kind='directMp3'");
          db.execute('''CREATE TABLE download_history (
            id INTEGER PRIMARY KEY, track_id INTEGER REFERENCES tracks(id) ON DELETE SET NULL,
            category TEXT NOT NULL DEFAULT 'music', name TEXT NOT NULL,
            local_path TEXT NOT NULL UNIQUE, folder TEXT NOT NULL,
            source TEXT NOT NULL, duration_ms INTEGER,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP, hidden INTEGER NOT NULL DEFAULT 0)''');
          // Keep completed-file references even when a track gets a new source later.
          var afterId = 0;
          while (true) {
            final completed = db.select(
                "SELECT * FROM tracks WHERE status='completed' AND local_path!='' AND id>? ORDER BY id LIMIT 100",
                [afterId]);
            if (completed.isEmpty) break;
            for (final row in completed) {
              afterId = row['id'] as int;
              final local = row['local_path'] as String;
              final separator = local.lastIndexOf(RegExp(r'[/\\]'));
              db.execute(
                  '''INSERT OR IGNORE INTO download_history
              (track_id,name,local_path,folder,source,duration_ms) VALUES(?,?,?,?,?,?)''',
                  [
                    row['id'],
                    separator < 0 ? local : local.substring(separator + 1),
                    local,
                    separator < 0 ? '' : local.substring(0, separator),
                    row['source_kind'],
                    row['resolved_duration_ms'] ?? row['duration_ms']
                  ]);
            }
          }
          db.execute(
              'CREATE INDEX history_folder_name ON download_history(hidden,folder,name)');
          db.execute(
              'CREATE INDEX tracks_transfer_status ON tracks(queue_hidden,status,id)');
          db.execute('PRAGMA user_version = 6');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 6) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              'ALTER TABLE tracks ADD COLUMN queue_priority INTEGER NOT NULL DEFAULT 0');
          db.execute(
              "ALTER TABLE tracks ADD COLUMN queue_run TEXT NOT NULL DEFAULT ''");
          db.execute(
              'CREATE INDEX tracks_priority ON tracks(queue_hidden,status,queue_priority DESC,collection_id,position)');
          db.execute('PRAGMA user_version = 7');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 7) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              'ALTER TABLE tracks ADD COLUMN queue_added INTEGER NOT NULL DEFAULT 0');
          db.execute('''CREATE TABLE download_run_additions (
            ordinal INTEGER PRIMARY KEY AUTOINCREMENT, run TEXT NOT NULL,
            track_id INTEGER NOT NULL REFERENCES tracks(id) ON DELETE CASCADE,
            UNIQUE(run,track_id))''');
          db.execute('PRAGMA user_version = 8');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 8) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              'ALTER TABLE collections ADD COLUMN editing_locked INTEGER NOT NULL DEFAULT 0');
          db.execute(
              "ALTER TABLE tracks ADD COLUMN custom_title TEXT NOT NULL DEFAULT ''");
          db.execute(
              "ALTER TABLE tracks ADD COLUMN recording_type TEXT NOT NULL DEFAULT ''");
          db.execute(
              "ALTER TABLE tracks ADD COLUMN source_authorization TEXT NOT NULL DEFAULT 'catalog'");
          db.execute(
              "UPDATE tracks SET recording_type=CASE source_kind WHEN 'deezerFull' THEN 'DEEZER_TRACK' WHEN 'youtubeMusic' THEN 'MUSIC_VIDEO_TYPE_ATV' ELSE '' END");
          db.execute("""UPDATE collections SET editing_locked=1 WHERE EXISTS(
            SELECT 1 FROM tracks t WHERE t.collection_id=collections.id
            AND (t.queue_run!='' OR t.status IN ('downloading','completed') OR t.local_path!=''
              OR EXISTS(SELECT 1 FROM download_history h WHERE h.track_id=t.id)))""");
          db.execute('PRAGMA user_version = 9');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 9) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute('''CREATE TABLE collection_groups (
            id INTEGER PRIMARY KEY, name TEXT NOT NULL, name_key TEXT NOT NULL UNIQUE)''');
          db.execute(
              'ALTER TABLE collections ADD COLUMN group_id INTEGER REFERENCES collection_groups(id) ON DELETE SET NULL');
          db.execute(
              "ALTER TABLE collections ADD COLUMN storage_name TEXT NOT NULL DEFAULT ''");
          db.execute('UPDATE collections SET storage_name=name');
          db.execute(
              'CREATE INDEX collections_group_id ON collections(group_id,id DESC)');
          db.execute('PRAGMA user_version = 10');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 10) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              "ALTER TABLE tracks ADD COLUMN redownload_state TEXT NOT NULL DEFAULT '' CHECK(redownload_state IN ('','review','approved'))");
          db.execute('PRAGMA user_version = 11');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 11) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              "ALTER TABLE collections ADD COLUMN cover_path TEXT NOT NULL DEFAULT ''");
          db.execute('PRAGMA user_version = 12');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 12) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              'ALTER TABLE tracks ADD COLUMN list_revision INTEGER NOT NULL DEFAULT 0');
          db.execute(
              'CREATE TABLE library_revision (id INTEGER PRIMARY KEY CHECK(id=1), revision INTEGER NOT NULL)');
          db.execute('INSERT INTO library_revision VALUES(1,0)');
          db.execute(
              'CREATE INDEX tracks_list_revision ON tracks(collection_id,list_revision)');
          final changed = db
              .select('PRAGMA table_info(tracks)')
              .map((r) => r['name'] as String)
              .where((name) => name != 'id' && name != 'list_revision')
              .map((name) => 'NEW."$name" IS NOT OLD."$name"')
              .join(' OR ');
          for (final event in ['INSERT', 'UPDATE']) {
            final guard = event == 'UPDATE' ? 'WHEN $changed' : '';
            db.execute('''CREATE TRIGGER tracks_list_${event.toLowerCase()}
              AFTER $event ON tracks $guard BEGIN
                UPDATE library_revision SET revision=revision+1 WHERE id=1;
                UPDATE tracks SET list_revision=(SELECT revision FROM library_revision WHERE id=1) WHERE id=NEW.id;
              END''');
          }
          db.execute(
              '''CREATE TRIGGER tracks_list_delete AFTER DELETE ON tracks BEGIN
            UPDATE library_revision SET revision=revision+1 WHERE id=1; END''');
          for (final event in ['INSERT', 'UPDATE', 'DELETE']) {
            final ref = event == 'DELETE' ? 'OLD' : 'NEW';
            db.execute(
                '''CREATE TRIGGER history_list_${event.toLowerCase()} AFTER $event ON download_history BEGIN
              UPDATE library_revision SET revision=revision+1 WHERE id=1;
              UPDATE tracks SET list_revision=(SELECT revision FROM library_revision WHERE id=1)
                WHERE id=$ref.track_id${event == 'UPDATE' ? ' OR id=OLD.track_id' : ''}; END''');
          }
          db.execute(
              '''CREATE TRIGGER collection_list_name AFTER UPDATE OF name ON collections WHEN NEW.name IS NOT OLD.name BEGIN
            UPDATE library_revision SET revision=revision+1 WHERE id=1;
            UPDATE tracks SET list_revision=(SELECT revision FROM library_revision WHERE id=1) WHERE collection_id=NEW.id; END''');
          db.execute('PRAGMA user_version=13');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 13) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute(
              "ALTER TABLE tracks ADD COLUMN source_id TEXT NOT NULL DEFAULT ''");
          db.execute(
              "ALTER TABLE music_candidates ADD COLUMN source_id TEXT NOT NULL DEFAULT ''");
          db.execute('DROP TRIGGER tracks_list_update');
          final changed = db
              .select('PRAGMA table_info(tracks)')
              .map((r) => r['name'] as String)
              .where((name) => name != 'id' && name != 'list_revision')
              .map((name) => 'NEW."$name" IS NOT OLD."$name"')
              .join(' OR ');
          db.execute(
              '''CREATE TRIGGER tracks_list_update AFTER UPDATE ON tracks WHEN $changed BEGIN
            UPDATE library_revision SET revision=revision+1 WHERE id=1;
            UPDATE tracks SET list_revision=(SELECT revision FROM library_revision WHERE id=1) WHERE id=NEW.id; END''');
          db.execute('PRAGMA user_version=14');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 14) {
        // New persisted localFile variant: prevent older apps from reading it
        // as an unknown source enum. Existing rows and files remain untouched.
        db.execute('PRAGMA user_version=15');
      }
      if (version <= 15) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute('''CREATE TABLE IF NOT EXISTS music_replacement_files (
            operation TEXT NOT NULL, track_id INTEGER NOT NULL,
            original TEXT NOT NULL, staging TEXT NOT NULL, folder TEXT NOT NULL,
            collection_id INTEGER NOT NULL,
            PRIMARY KEY(operation,track_id))''');
          db.execute('PRAGMA user_version=16');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 16) {
        db.execute('BEGIN IMMEDIATE');
        try {
          db.execute('''ALTER TABLE collections ADD COLUMN theme_color INTEGER
            CHECK(theme_color BETWEEN 0 AND 16777215)''');
          db.execute(
              'CREATE UNIQUE INDEX collections_theme_color ON collections(theme_color)');
          db.execute(
              'UPDATE collections SET theme_color=${_availablePlaylistColor('collections.id')}');
          db.execute(
              '''CREATE TRIGGER collections_assign_color AFTER INSERT ON collections
            WHEN NEW.theme_color IS NULL BEGIN
              UPDATE collections SET theme_color=${_availablePlaylistColor('NEW.id')} WHERE id=NEW.id;
            END''');
          db.execute('DROP TRIGGER collection_list_name');
          db.execute(
              '''CREATE TRIGGER collection_list_name AFTER UPDATE OF name,theme_color ON collections
            WHEN NEW.name IS NOT OLD.name OR NEW.theme_color IS NOT OLD.theme_color BEGIN
              UPDATE library_revision SET revision=revision+1 WHERE id=1;
              UPDATE tracks SET list_revision=(SELECT revision FROM library_revision WHERE id=1) WHERE collection_id=NEW.id;
            END''');
          db.execute('PRAGMA user_version=17');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 17) {
        db.execute('BEGIN IMMEDIATE');
        try {
          // Existing playlists keep their "<name> [id]" folder under the old
          // root. New ones use output_root (empty: the default root) plus a
          // folder named after the playlist, reserved in output_folder.
          db.execute(
              "ALTER TABLE collections ADD COLUMN output_root TEXT NOT NULL DEFAULT ''");
          db.execute(
              "ALTER TABLE collections ADD COLUMN output_folder TEXT NOT NULL DEFAULT ''");
          db.execute(
              'ALTER TABLE collections ADD COLUMN legacy_folder INTEGER NOT NULL DEFAULT 0');
          db.execute('UPDATE collections SET legacy_folder=1');
          db.execute('PRAGMA user_version=18');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 18) {
        db.execute('BEGIN IMMEDIATE');
        try {
          // Photos and videos captured from web pages, optionally grouped in
          // media playlists. Each download keeps its own destination folder.
          db.execute('''CREATE TABLE IF NOT EXISTS media_playlists (
            id INTEGER PRIMARY KEY,
            name TEXT NOT NULL CHECK(length(name) BETWEEN 1 AND 120),
            theme_color INTEGER NOT NULL UNIQUE,
            output_root TEXT NOT NULL DEFAULT '',
            output_folder TEXT NOT NULL DEFAULT '',
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP)''');
          db.execute('''CREATE TABLE IF NOT EXISTS media_downloads (
            id INTEGER PRIMARY KEY,
            playlist_id INTEGER REFERENCES media_playlists(id) ON DELETE SET NULL,
            kind TEXT NOT NULL CHECK(kind IN ('image','video')),
            via TEXT NOT NULL CHECK(via IN ('direct','extractor')),
            source_id TEXT NOT NULL,
            title TEXT NOT NULL,
            page_url TEXT NOT NULL,
            media_url TEXT NOT NULL,
            entry TEXT NOT NULL DEFAULT '',
            width INTEGER NOT NULL DEFAULT 0,
            height INTEGER NOT NULL DEFAULT 0,
            duration_ms INTEGER NOT NULL DEFAULT 0,
            folder TEXT NOT NULL,
            local_path TEXT NOT NULL DEFAULT '',
            status TEXT NOT NULL DEFAULT 'queued'
              CHECK(status IN ('queued','downloading','completed','failed','stopped')),
            error TEXT NOT NULL DEFAULT '',
            bytes INTEGER,
            created_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP,
            completed_at TEXT)''');
          db.execute(
              'CREATE INDEX IF NOT EXISTS media_downloads_status ON media_downloads(status,id)');
          db.execute(
              'CREATE INDEX IF NOT EXISTS media_downloads_playlist ON media_downloads(playlist_id)');
          db.execute('PRAGMA user_version=19');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      if (version <= 19) {
        db.execute('BEGIN IMMEDIATE');
        try {
          // Resolution chosen to reduce each media download and a note about
          // the finished file (such as an original resolution kept).
          final columns = {
            for (final row in db.select('PRAGMA table_info(media_downloads)'))
              row['name'] as String
          };
          if (!columns.contains('max_height')) {
            db.execute(
                'ALTER TABLE media_downloads ADD COLUMN max_height INTEGER NOT NULL DEFAULT 0 CHECK(max_height BETWEEN 0 AND 4320)');
          }
          if (!columns.contains('note')) {
            db.execute(
                "ALTER TABLE media_downloads ADD COLUMN note TEXT NOT NULL DEFAULT ''");
          }
          db.execute('PRAGMA user_version=20');
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      }
      // Preserve explicit submissions made by an older build before clearing
      // the interrupted execution's transient order.
      db.execute(
          '''UPDATE tracks SET queue_added=1 WHERE queue_added=0 AND id IN (
        SELECT track_id FROM download_run_additions)''');
      db.execute('DELETE FROM download_run_additions');
      db.execute(
          "UPDATE tracks SET status='ready', error='Transferência interrompida; pronta para reiniciar.' WHERE status='downloading'");
    });
  }
}

// Start with separated hues. If one is taken, the odd step visits the full
// RGB space without repeats. The index makes each collision check cheap.
String _availablePlaylistColor(String id) {
  const defaults = [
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
  final branches = [
    for (var i = 0; i < defaults.length; i++)
      'WHEN ${i + 1} THEN ${defaults[i]}'
  ].join(' ');
  return '''(
    WITH RECURSIVE candidates(step,rgb) AS (
      SELECT 0, CASE $id $branches ELSE (($id&0xFFFFFF)*0x9E3779)&0xFFFFFF END
      UNION ALL
      SELECT step+1,(rgb+0x9E3779)&0xFFFFFF FROM candidates
      WHERE step<0xFFFFFF AND EXISTS(SELECT 1 FROM collections WHERE theme_color=rgb)
    )
    SELECT rgb FROM candidates
    WHERE NOT EXISTS(SELECT 1 FROM collections WHERE theme_color=rgb) LIMIT 1
  )''';
}
