import '../../core/storage/database.dart';
import 'package:sqlite3/sqlite3.dart';
import '../library/domain/models.dart';
import 'music_link.dart';

/// Appends occurrences and active-run membership in one short transaction.
class MusicLinkRepository {
  const MusicLinkRepository(this.database);
  final AppDatabase database;

  Future<List<int>> append(int collectionId, List<ResolvedMusicLink> links,
          {String? run,
          bool enqueue = true,
          List<Track> replaced = const []}) =>
      database.run((db) {
        if (links.isEmpty || links.length > 10000 || (run?.length ?? 0) > 100) {
          throw ArgumentError('Lote inválido.');
        }
        db.execute('BEGIN IMMEDIATE');
        try {
          if (db.select('SELECT id FROM collections WHERE id=?',
              [collectionId]).isEmpty) {
            throw const FormatException('A coleção não está disponível.');
          }
          final size = db.select(
              'SELECT COUNT(*) AS n,COALESCE(MAX(position),0) AS last FROM tracks WHERE collection_id=?',
              [collectionId]).first;
          final removeIds = replaced.map((t) => t.id).toSet();
          if (removeIds.length != replaced.length) {
            throw const FormatException('Revisão inválida.');
          }
          var nextId = db
              .select('SELECT COALESCE(MAX(id),0) AS n FROM tracks')
              .single['n'] as int;
          for (final old in replaced) {
            final rows = db.select(
                'SELECT * FROM tracks WHERE id=? AND collection_id=?',
                [old.id, collectionId]);
            if (rows.isEmpty ||
                rows.single['status'] == 'downloading' ||
                rows.single['local_path'] != old.localPath ||
                rows.single['position'] != old.position ||
                rows.single['title'] != old.title ||
                rows.single['artist'] != old.artist ||
                rows.single['media_url'] != old.mediaUrl ||
                rows.single['source_url'] != old.sourceUrl) {
              throw const FormatException(
                  'A faixa mudou durante a revisão. Adicione os links novamente.');
            }
            if (old.localPath.isNotEmpty &&
                db.select('SELECT id FROM tracks WHERE local_path=?',
                    [old.localPath]).any((r) => !removeIds.contains(r['id']))) {
              throw const FormatException(
                  'O arquivo antigo também é usado por outra faixa. Nada foi substituído.');
            }
          }
          if ((size['n'] as int) - replaced.length + links.length > 10000) {
            throw const FormatException('Limite de 10.000 faixas por coleção.');
          }
          for (final old in replaced) {
            if (old.localPath.isNotEmpty) {
              db.execute(
                  'DELETE FROM download_history WHERE track_id=? AND local_path=?',
                  [old.id, old.localPath]);
            }
            db.execute('DELETE FROM tracks WHERE id=? AND collection_id=?',
                [old.id, collectionId]);
          }
          var position = db.select(
              'SELECT COALESCE(MAX(position),0) AS last FROM tracks WHERE collection_id=?',
              [collectionId]).single['last'] as int;
          final ids = <int>[];
          for (final entry in links) {
            final draft = entry.draft, source = entry.source;
            if (entry.alternatives.length > 32 ||
                draft.title.trim().isEmpty ||
                draft.title.length > 400 ||
                (source != null &&
                    !source.isFullRecording &&
                    !(entry.pinned && source.kind == SourceKind.youtube))) {
              throw const FormatException('Metadados ou fonte inválidos.');
            }
            final kind = source?.kind ?? draft.sourceKind;
            final url = source?.pageUrl ?? draft.mediaUrl;
            if (entry.ready && (kind == SourceKind.none || url.isEmpty)) {
              throw const FormatException('A fonte ainda não está pronta.');
            }
            db.execute(
                '''INSERT INTO tracks(id,collection_id,position,title,artist,album,
              duration_ms,isrc,cover_url,source_url,media_url,source_kind,status,selected,
              explicit,match_status,manual_url,manual_mode,queue_added,
              resolved_title,resolved_artist,resolved_album,resolved_duration_ms,resolved_cover_url,error)
              VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,1,?,?,?,'originalAudio',?,?,?,?,?,?,?)''',
                [
                  ++nextId,
                  collectionId,
                  ++position,
                  draft.title,
                  draft.artist,
                  draft.album,
                  draft.durationMs,
                  draft.isrc,
                  draft.coverUrl,
                  entry.link.url,
                  url,
                  kind.name,
                  entry.ready ? 'ready' : 'pending',
                  draft.explicit == null ? null : (draft.explicit! ? 1 : 0),
                  entry.pinned
                      ? 'manual'
                      : source != null
                          ? 'confirmed'
                          : entry.alternatives.isEmpty
                              ? 'pending'
                              : 'review',
                  entry.pinned ? entry.link.url : '',
                  enqueue || run != null ? 1 : 0,
                  source?.title ?? '',
                  source?.artist ?? '',
                  source?.album ?? '',
                  source?.durationMs,
                  source?.coverUrl ?? '',
                  !entry.ready && entry.pinned
                      ? (entry.pendingReason.isNotEmpty
                          ? entry.pendingReason
                          : 'Fonte aguardando conexão ou suporte de download nesta plataforma.')
                      : '',
                ]);
            final id = db.lastInsertRowId;
            ids.add(id);
            db.execute(
                'UPDATE tracks SET source_id=?,recording_type=?,source_authorization=? WHERE id=?',
                [
                  source?.sourceId ?? draft.sourceId,
                  source?.recordingType ?? draft.recordingType,
                  entry.pinned &&
                          [
                            SourceKind.youtube,
                            SourceKind.soundcloud,
                            SourceKind.webAudio
                          ].contains(kind)
                      ? 'manualLink'
                      : 'catalog',
                  id
                ]);
            if (kind == SourceKind.webAudio) {
              db.execute(
                  "UPDATE tracks SET manual_mode='extractAudio' WHERE id=?",
                  [id]);
            }
            for (var i = 0; i < entry.alternatives.length; i++) {
              final c = entry.alternatives[i];
              db.execute(
                  'INSERT INTO music_candidates VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)',
                  [
                    id,
                    i,
                    c.kind.name,
                    c.title,
                    c.artist,
                    c.album,
                    c.durationMs,
                    c.pageUrl,
                    c.coverUrl,
                    c.isrc,
                    c.recordingType,
                    c.explicit == null ? null : (c.explicit! ? 1 : 0),
                    c.sourceId,
                  ]);
            }
            if (run != null) {
              db.execute(
                  'INSERT INTO download_run_additions(run,track_id) VALUES(?,?)',
                  [run, id]);
            }
          }
          db.execute('COMMIT');
          return ids;
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      });
  // Called inside a short transaction. Manual source edits preserve requested metadata.
  static void replaceSource(Database db, int id, ResolvedMusicLink entry,
      {bool replaceRequested = false}) {
    final c = entry.source, d = entry.draft;
    if (entry.alternatives.length > 32 ||
        (c != null &&
            !c.isFullRecording &&
            !(entry.pinned && c.kind == SourceKind.youtube))) {
      throw const FormatException('Fonte não confirmada.');
    }
    if (replaceRequested) {
      db.execute(
          'UPDATE tracks SET title=?,artist=?,album=?,duration_ms=?,isrc=?,cover_url=?,source_url=?,explicit=? WHERE id=?',
          [
            d.title,
            d.artist,
            d.album,
            d.durationMs,
            d.isrc,
            d.coverUrl,
            entry.link.url,
            d.explicit == null
                ? null
                : d.explicit!
                    ? 1
                    : 0,
            id
          ]);
    }
    db.execute(
        "UPDATE tracks SET source_id=?,media_url=?,source_kind=?,status=?,match_status=?,manual_url=?,manual_mode='originalAudio',resolved_title=?,resolved_artist=?,resolved_album=?,resolved_duration_ms=?,resolved_cover_url=?,recording_type=?,source_authorization=?,queue_hidden=0,error=? WHERE id=?",
        [
          c?.sourceId ?? d.sourceId,
          c?.pageUrl ?? d.mediaUrl,
          (c?.kind ?? d.sourceKind).name,
          entry.ready ? 'ready' : 'pending',
          entry.pinned
              ? 'manual'
              : c != null
                  ? 'confirmed'
                  : entry.alternatives.isNotEmpty
                      ? 'review'
                      : 'pending',
          entry.pinned ? entry.link.url : '',
          c?.title ?? '',
          c?.artist ?? '',
          c?.album ?? '',
          c?.durationMs,
          c?.coverUrl ?? '',
          c?.recordingType ?? '',
          entry.pinned &&
                  [SourceKind.youtube, SourceKind.soundcloud].contains(c?.kind)
              ? 'manualLink'
              : 'catalog',
          entry.ready ? '' : entry.pendingReason,
          id
        ]);
    db.execute('DELETE FROM music_candidates WHERE track_id=?', [id]);
    for (var i = 0; i < entry.alternatives.length; i++) {
      final a = entry.alternatives[i];
      db.execute(
          'INSERT INTO music_candidates VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?)', [
        id,
        i,
        a.kind.name,
        a.title,
        a.artist,
        a.album,
        a.durationMs,
        a.pageUrl,
        a.coverUrl,
        a.isrc,
        a.recordingType,
        a.explicit == null
            ? null
            : a.explicit!
                ? 1
                : 0,
        a.sourceId
      ]);
    }
  }

  Future<void> setSource(int id, ResolvedMusicLink entry) => database.run((db) {
        db.execute('BEGIN IMMEDIATE');
        try {
          final rows = db.select(
              'SELECT status,redownload_state FROM tracks WHERE id=?', [id]);
          if (rows.isEmpty ||
              ['downloading', 'completed'].contains(rows.first['status'])) {
            throw const FormatException(
                'Não é possível trocar a fonte de uma faixa em transferência ou concluída.');
          }
          replaceSource(db, id, entry);
          if (rows.first['redownload_state'] != '') {
            db.execute('UPDATE tracks SET redownload_state=? WHERE id=?',
                [entry.pinned && entry.ready ? 'approved' : 'review', id]);
          }
          db.execute('COMMIT');
        } catch (_) {
          rollbackAfterFailure(db);
          rethrow;
        }
      });
}
