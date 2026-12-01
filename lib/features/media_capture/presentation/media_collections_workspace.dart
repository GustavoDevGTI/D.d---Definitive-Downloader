import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/app_notice.dart';
import '../../../app/theme.dart';
import '../../../core/application/operation_message.dart';
import '../../library/domain/models.dart' show formatDuration;
import '../../workspace/presentation/download_action_button.dart';
import '../../workspace/presentation/workspace_components.dart';
import '../application/media_downloads_controller.dart';
import '../data/media_previews.dart';
import '../domain/media_capture.dart';
import 'media_playlist_dialogs.dart';

/// Vídeos e Fotos → Coleções: the media playlists, their folders and media.
class MediaCollectionsWorkspace extends StatefulWidget {
  const MediaCollectionsWorkspace(
      {super.key,
      required this.controller,
      required this.pickFolder,
      required this.openFolder,
      required this.openFile,
      required this.displayPath,
      required this.onCapture});
  final MediaDownloadsController controller;
  final Future<String?> Function() pickFolder;
  final Future<void> Function(String path) openFolder, openFile;
  final String Function(String path) displayPath;

  /// Opens Capturar mídias (with the playlist chosen to receive it, if any).
  final VoidCallback onCapture;
  @override
  State<MediaCollectionsWorkspace> createState() =>
      _MediaCollectionsWorkspaceState();
}

/// Opened list: a playlist id, or [_loose] for media without a playlist.
const _loose = 0;

class _MediaCollectionsWorkspaceState extends State<MediaCollectionsWorkspace> {
  final _search = TextEditingController();
  int? _open;
  List<MediaDownload> _items = const [];
  final Set<int> _selected = {};
  int _loadedRevision = -1, _loadedList = -1;
  bool _loading = false, _working = false;

  MediaDownloadsController get c => widget.controller;

  MediaPlaylist? get _playlist => _open == null || _open == _loose
      ? null
      : c.playlists.where((list) => list.id == _open).firstOrNull;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  void _openList(int? id) => setState(() {
        _open = id;
        _items = const [];
        _selected.clear();
        _loadedRevision = -1;
      });

  /// Reloads the open list whenever the records change.
  void _refresh() {
    final open = _open;
    if (open == null ||
        _loading ||
        (_loadedRevision == c.revision && _loadedList == open)) {
      return;
    }
    _loading = true;
    final revision = c.revision;
    unawaited(c.itemsOf(open == _loose ? null : open).then((items) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        if (_open != open) return;
        _items = items;
        _loadedRevision = revision;
        _loadedList = open;
        _selected.retainAll(items.map((item) => item.id));
      });
    }, onError: (Object error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadedRevision = revision;
        _loadedList = open;
      });
      unawaited(showAppNotice(context, message: operationMessage(error)));
    }));
  }

  Future<void> _run(Future<String?> Function() action) async {
    if (_working) return;
    setState(() => _working = true);
    String? message;
    try {
      message = await action();
    } catch (error) {
      message = operationMessage(error);
    } finally {
      if (mounted) setState(() => _working = false);
    }
    if (message != null && message.isNotEmpty && mounted) {
      await showAppNotice(context, message: message);
    }
  }

  Set<int> _usedColors([MediaPlaylist? except]) => {
        for (final list in c.playlists)
          if (list.id != except?.id) list.color
      };

  Future<void> _create() async {
    MediaPlaylist? created;
    final saved = await showDialog<bool>(
        context: context,
        builder: (_) => MediaPlaylistEditor(
            color: mediaPlaylistColor(_usedColors()),
            usedColors: _usedColors(),
            root: c.root,
            displayPath: widget.displayPath,
            pickFolder: c.canChooseFolder ? widget.pickFolder : null,
            onSave: (name, color, root) async {
              try {
                created = await c.createPlaylist(name, root, color: color);
                return null;
              } catch (error) {
                return operationMessage(error);
              }
            }));
    if (saved == true && created != null && mounted) _openList(created!.id);
  }

  Future<void> _edit(MediaPlaylist playlist) => showDialog<bool>(
      context: context,
      builder: (_) => MediaPlaylistEditor(
          playlist: playlist,
          color: playlist.color,
          usedColors: _usedColors(playlist),
          onSave: (name, color, _) async {
            try {
              await c.editPlaylist(playlist, name, color);
              return null;
            } catch (error) {
              return operationMessage(error);
            }
          }));

  Future<void> _changeFolder(MediaPlaylist playlist) async {
    final root = await widget.pickFolder();
    if (root == null || !mounted) return;
    await _run(() async {
      final folder = await c.movePlaylistFolder(playlist, root);
      return 'As próximas mídias de “${playlist.name}” vão para ${widget.displayPath(folder)}. Os arquivos já salvos continuam onde estão.';
    });
  }

  Future<void> _delete(MediaPlaylist playlist) async {
    final approved = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Excluir playlist de mídias?'),
                content: Text(
                    'Excluir “${playlist.name}”? ${playlist.count == 1 ? 'A mídia continua' : 'As ${playlist.count} mídias continuam'} em Downloads, sem playlist, e os arquivos continuam nas pastas.'),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context, false),
                      child: const Text('Cancelar')),
                  FilledButton(
                      key: const ValueKey('media-collection-delete-confirm'),
                      onPressed: () => Navigator.pop(context, true),
                      child: const Text('Excluir playlist')),
                ]));
    if (approved != true || !mounted) return;
    if (_open == playlist.id) _openList(null);
    await _run(() async {
      await c.deletePlaylist(playlist);
      return null;
    });
  }

  void _captureInto(MediaPlaylist? playlist) {
    c.captureInto(playlist);
    widget.onCapture();
  }

  Future<void> _move(List<int> ids) async {
    final choice = await pickMediaDestination(context, c.playlists,
        current: _playlist?.id);
    if (choice == null || !mounted) return;
    await _run(() async {
      final count = await c.assign(ids, choice.playlist);
      final where = choice.playlist == null
          ? 'para Sem playlist'
          : 'para “${choice.playlist!.name}”';
      return '${count == 1 ? '1 mídia movida' : '$count mídias movidas'} $where. Arquivos já salvos continuam onde estão.';
    });
  }

  Future<void> _removeFromPlaylist(List<int> ids) async {
    await _run(() async {
      final count = await c.assign(ids, null);
      return '${count == 1 ? '1 mídia saiu' : '$count mídias saíram'} da playlist. Os arquivos continuam na pasta.';
    });
  }

  Future<void> _openFile(MediaDownload item) async {
    try {
      await widget.openFile(item.localPath);
    } catch (error) {
      if (mounted) {
        await showAppNotice(context,
            message:
                'Não foi possível abrir ${item.title}: ${operationMessage(error)}');
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        if (_open != null && _open != _loose && _playlist == null) {
          // The playlist was deleted elsewhere.
          _open = null;
        }
        if (_open == null) return _list(context);
        _refresh();
        return _detail(context);
      });

  // ---- Playlists ----

  Widget _list(BuildContext context) {
    final density = AppDensity.of(context);
    final query = _search.text.trim().toLowerCase();
    final shown = c.playlists
        .where(
            (list) => query.isEmpty || list.name.toLowerCase().contains(query))
        .toList();
    return ListView(primary: false, padding: EdgeInsets.zero, children: [
      const Text('Playlists de mídias',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700)),
      const SizedBox(height: 12),
      LayoutBuilder(
          builder: (context, box) => Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                        width: box.maxWidth < 480
                            ? box.maxWidth
                            : box.maxWidth - 160,
                        child: TextField(
                            key: const ValueKey('media-collection-search'),
                            controller: _search,
                            maxLength: 120,
                            decoration: InputDecoration(
                                hintText: 'Buscar playlists de mídias',
                                counterText: '',
                                prefixIcon: const Icon(Icons.search, size: 19),
                                suffixIcon: _search.text.isEmpty
                                    ? null
                                    : IconButton(
                                        tooltip: 'Limpar busca',
                                        icon: const Icon(Icons.close, size: 18),
                                        onPressed: () =>
                                            setState(_search.clear))),
                            onChanged: (_) => setState(() {}))),
                    FilledButton.icon(
                        key: const ValueKey('media-collection-create'),
                        onPressed: _working ? null : () => unawaited(_create()),
                        style: FilledButton.styleFrom(
                            minimumSize: Size(0, density.control),
                            visualDensity: VisualDensity.standard,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(10))),
                        icon: const Icon(Icons.add, size: 18),
                        label: const Text('Nova playlist')),
                  ])),
      const SizedBox(height: 16),
      if (c.playlists.isEmpty && c.looseCount == 0)
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text(
                'Crie uma playlist ou capture fotos e vídeos de uma página.',
                style: TextStyle(fontSize: 12, color: AppColors.muted)))
      else if (shown.isEmpty && query.isNotEmpty)
        const Padding(
            padding: EdgeInsets.symmetric(vertical: 20),
            child: Text('Nenhuma playlist encontrada.',
                style: TextStyle(fontSize: 12, color: AppColors.muted))),
      for (final playlist in shown)
        Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: LayoutBuilder(
                builder: (context, box) => Row(children: [
                      Expanded(
                          child: WorkspaceNavigationButton(
                              key: ValueKey(
                                  'media-collection-open-${playlist.id}'),
                              title: playlist.name,
                              subtitle: _summary(playlist),
                              icon: Icons.photo_library_outlined,
                              accent: Color(0xFF000000 | playlist.color),
                              onPressed: () => _openList(playlist.id))),
                      const SizedBox(width: 8),
                      _menu(playlist, box.maxWidth >= 600),
                    ]))),
      if (c.looseCount > 0 && query.isEmpty)
        WorkspaceNavigationButton(
            key: const ValueKey('media-collection-open-loose'),
            title: 'Mídias sem playlist',
            subtitle: c.looseCount == 1 ? '1 mídia' : '${c.looseCount} mídias',
            icon: Icons.perm_media_outlined,
            onPressed: () => _openList(_loose)),
    ]);
  }

  static String _summary(MediaPlaylist playlist) => [
        playlist.count == 1 ? '1 mídia' : '${playlist.count} mídias',
        if (playlist.photos > 0)
          playlist.photos == 1 ? '1 foto' : '${playlist.photos} fotos',
        if (playlist.videos > 0)
          playlist.videos == 1 ? '1 vídeo' : '${playlist.videos} vídeos',
        if (playlist.bytes > 0) formatMediaBytes(playlist.bytes),
        if (playlist.active > 0) '${playlist.active} na fila',
      ].join(' · ');

  Widget _menu(MediaPlaylist playlist, bool showLabel) =>
      PopupMenuButton<String>(
          key: ValueKey('media-collection-menu-${playlist.id}'),
          tooltip: 'Gerenciar playlist',
          enabled: !_working,
          onSelected: (action) {
            switch (action) {
              case 'edit':
                unawaited(_edit(playlist));
              case 'capture':
                _captureInto(playlist);
              case 'destination':
                unawaited(_changeFolder(playlist));
              case 'folder':
                unawaited(widget.openFolder(playlist.folder));
              case 'delete':
                unawaited(_delete(playlist));
            }
          },
          itemBuilder: (_) => [
                for (final action in [
                  ('edit', Icons.edit_outlined, 'Editar nome e cor'),
                  (
                    'capture',
                    Icons.add_link_rounded,
                    'Capturar para esta playlist'
                  ),
                  if (c.canChooseFolder)
                    (
                      'destination',
                      Icons.drive_folder_upload_outlined,
                      'Pasta de destino'
                    ),
                  ('folder', Icons.folder_open_outlined, 'Abrir pasta'),
                  ('delete', Icons.delete_outline, 'Excluir playlist'),
                ])
                  PopupMenuItem(
                      key: ValueKey(
                          'media-collection-${action.$1}-${playlist.id}'),
                      value: action.$1,
                      child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: Icon(action.$2,
                              color: action.$1 == 'delete'
                                  ? AppColors.accentActive
                                  : AppColors.secondary),
                          title: Text(action.$3))),
              ],
          child: Padding(
              padding: EdgeInsets.all(AppDensity.of(context).desktop ? 10 : 14),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const Icon(Icons.tune_rounded,
                    size: 20, color: AppColors.secondary),
                if (showLabel) ...[
                  const SizedBox(width: 8),
                  const Text('Gerenciar',
                      style: TextStyle(
                          fontWeight: FontWeight.w600,
                          color: AppColors.secondary)),
                ],
              ])));

  // ---- One playlist ----

  Widget _detail(BuildContext context) {
    final playlist = _playlist;
    final accent = playlist == null ? null : Color(0xFF000000 | playlist.color);
    final ids = _items.map((item) => item.id).toSet();
    final chosen = [
      for (final item in _items)
        if (_selected.contains(item.id) &&
            item.status != MediaDownloadStatus.downloading)
          item.id
    ];
    final allChecked = ids.isNotEmpty && ids.every(_selected.contains);
    final someChecked = ids.any(_selected.contains);
    final page =
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        IconButton(
            key: const ValueKey('media-collection-back'),
            tooltip: 'Voltar às playlists',
            onPressed: () => _openList(null),
            icon: const Icon(Icons.arrow_back_rounded)),
        if (playlist != null) ...[
          MediaPlaylistDot(playlist.color, size: 14),
          const SizedBox(width: 10),
        ],
        Expanded(
            child:
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(playlist?.name ?? 'Mídias sem playlist',
              key: const ValueKey('media-collection-title'),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          Text(
              playlist == null
                  ? 'Cada mídia fica na pasta em que foi salva.'
                  : '${_summary(playlist)} · ${widget.displayPath(playlist.folder)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 12, color: AppColors.muted)),
        ])),
        if (playlist != null)
          _menu(playlist, MediaQuery.sizeOf(context).width >= 900),
      ]),
      const SizedBox(height: 10),
      Wrap(spacing: 8, runSpacing: 8, children: [
        IconButton.outlined(
            key: const ValueKey('media-collection-capture'),
            tooltip: playlist == null
                ? 'Capturar mídias'
                : 'Capturar mídias para esta playlist',
            onPressed: () => _captureInto(playlist),
            style: downloadActionStyle(DownloadActionColors.add),
            icon: const Icon(Icons.add_link_rounded)),
        if (playlist != null)
          IconButton.outlined(
              key: const ValueKey('media-collection-folder'),
              tooltip: 'Abrir pasta da playlist',
              onPressed: () => unawaited(widget.openFolder(playlist.folder)),
              style: downloadActionStyle(DownloadActionColors.utility),
              icon: const Icon(Icons.folder_open_outlined)),
        IconButton.outlined(
            key: const ValueKey('media-collection-move'),
            tooltip: 'Mover as selecionadas para outra playlist',
            onPressed: chosen.isEmpty || _working
                ? null
                : () => unawaited(_move(chosen)),
            style: downloadActionStyle(DownloadActionColors.utility),
            icon: const Icon(Icons.drive_file_move_outline)),
        if (playlist != null)
          IconButton.outlined(
              key: const ValueKey('media-collection-remove'),
              tooltip: 'Tirar as selecionadas da playlist (os arquivos ficam)',
              onPressed: chosen.isEmpty || _working
                  ? null
                  : () => unawaited(_removeFromPlaylist(chosen)),
              style: downloadActionStyle(DownloadActionColors.utility),
              icon: const Icon(Icons.playlist_remove_rounded)),
      ]),
      const SizedBox(height: 12),
      Expanded(
          child: WorkspacePanel(
              padding: EdgeInsets.zero,
              child: Column(children: [
                Container(
                    color: AppColors.navigation,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                    child: Row(children: [
                      Theme(
                          data: Theme.of(context).copyWith(
                              checkboxTheme: CheckboxThemeData(
                                  side: const BorderSide(color: Colors.white70),
                                  fillColor: WidgetStateProperty.resolveWith(
                                      (states) =>
                                          states.contains(WidgetState.selected)
                                              ? AppColors.secondary
                                              : Colors.transparent))),
                          child: Checkbox(
                              semanticLabel: 'Selecionar todas as mídias',
                              value: allChecked
                                  ? true
                                  : someChecked
                                      ? null
                                      : false,
                              tristate: true,
                              onChanged: ids.isEmpty
                                  ? null
                                  : (_) => setState(() => allChecked
                                      ? _selected.removeAll(ids)
                                      : _selected.addAll(ids)))),
                      Expanded(
                          child: Text(
                              someChecked
                                  ? '${ids.where(_selected.contains).length} de ${ids.length} selecionadas'
                                  : 'Mídias',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600))),
                    ])),
                Expanded(
                    child: _items.isEmpty
                        ? Center(
                            child: Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                    _loading || _loadedRevision != c.revision
                                        ? 'Carregando mídias…'
                                        : 'Nenhuma mídia aqui ainda. Use Capturar mídias para trazer fotos e vídeos.',
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(
                                        color: AppColors.muted))))
                        : ListView.builder(
                            itemCount: _items.length,
                            itemBuilder: (context, i) {
                              final item = _items[i];
                              return _MediaItemRow(
                                  item: item,
                                  index: i,
                                  accent: accent,
                                  checked: _selected.contains(item.id),
                                  current: c.currentId == item.id,
                                  displayPath: widget.displayPath,
                                  onChanged: (value) => setState(() => value
                                      ? _selected.add(item.id)
                                      : _selected.remove(item.id)),
                                  onOpen: item.status ==
                                          MediaDownloadStatus.completed
                                      ? () => unawaited(_openFile(item))
                                      : null);
                            })),
              ]))),
    ]);
    return LayoutBuilder(
        builder: (context, constraints) => constraints.maxHeight >= 320
            ? page
            : SingleChildScrollView(child: SizedBox(height: 320, child: page)));
  }
}

class _MediaItemRow extends StatelessWidget {
  const _MediaItemRow(
      {required this.item,
      required this.index,
      required this.accent,
      required this.checked,
      required this.current,
      required this.displayPath,
      required this.onChanged,
      this.onOpen});
  final MediaDownload item;
  final int index;
  final Color? accent;
  final bool checked, current;
  final String Function(String) displayPath;
  final ValueChanged<bool> onChanged;
  final VoidCallback? onOpen;

  String get _status => switch (item.status) {
        MediaDownloadStatus.queued => 'Na fila',
        MediaDownloadStatus.downloading => 'Recebendo…',
        MediaDownloadStatus.completed => '',
        MediaDownloadStatus.failed => 'Erro',
        MediaDownloadStatus.stopped => 'Parado',
      };

  @override
  Widget build(BuildContext context) {
    final resolution = mediaResolutionLabel(item.width, item.height);
    final details = [
      item.kind == MediaKind.video ? 'Vídeo' : 'Foto',
      if (item.status != MediaDownloadStatus.completed && item.maxHeight > 0)
        'até ${mediaLimitLabel(item.maxHeight)}'
      else if (resolution.isNotEmpty)
        resolution,
      if (item.durationMs > 0) formatDuration(item.durationMs),
      if (item.bytes != null && item.status == MediaDownloadStatus.completed)
        formatMediaBytes(item.bytes!),
      if (_status.isNotEmpty) _status,
      item.host,
    ].join(' · ');
    final background = checked
        ? (accent == null
            ? AppColors.accentSoft
            : Color.alphaBlend(accent!.withAlpha(64), Colors.white))
        : index.isOdd
            ? Color.alphaBlend(
                AppColors.accentSoft.withAlpha(100), Colors.white)
            : Colors.white;
    final hint = item.error.isNotEmpty
        ? item.error
        : item.note.isNotEmpty
            ? item.note
            : displayPath(
                item.localPath.isNotEmpty ? item.localPath : item.folder);
    return Material(
        key: ValueKey('media-collection-item-${item.id}'),
        color: background,
        child: InkWell(
            onTap: onOpen,
            child: Container(
                decoration: const BoxDecoration(
                    border: Border(bottom: BorderSide(color: AppColors.line))),
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Row(children: [
                  Checkbox(
                      semanticLabel: 'Selecionar ${item.title}',
                      value: checked,
                      onChanged: (value) => onChanged(value ?? false)),
                  _LocalThumbnail(item: item),
                  const SizedBox(width: 10),
                  Expanded(
                      child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                        Text(item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w600)),
                        Tooltip(
                            message: hint,
                            child: Text(details,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                    fontSize: 11,
                                    color: item.status ==
                                            MediaDownloadStatus.failed
                                        ? AppColors.accentActive
                                        : AppColors.muted))),
                        if (current) ...[
                          const SizedBox(height: 4),
                          LinearProgressIndicator(
                              minHeight: 3,
                              color: accent ?? AppColors.accent,
                              backgroundColor: AppColors.accentSoft),
                        ],
                      ])),
                  if (onOpen != null)
                    IconButton(
                        tooltip: 'Abrir arquivo',
                        onPressed: onOpen,
                        icon: const Icon(Icons.open_in_new_rounded,
                            size: 18, color: AppColors.secondary)),
                ]))));
  }
}

/// Saved photos show themselves; videos and pending items show an icon.
class _LocalThumbnail extends StatelessWidget {
  const _LocalThumbnail({required this.item});
  final MediaDownload item;

  @override
  Widget build(BuildContext context) {
    final icon = Icon(
        item.kind == MediaKind.video
            ? Icons.movie_outlined
            : Icons.image_outlined,
        color: AppColors.secondary);
    final photo = item.kind == MediaKind.image &&
        item.status == MediaDownloadStatus.completed &&
        item.localPath.isNotEmpty;
    return ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Container(
            width: 64,
            height: 48,
            color: AppColors.surface,
            alignment: Alignment.center,
            child: photo
                ? Image(
                    image: MediaPreviews.localPhoto(item.localPath),
                    fit: BoxFit.cover,
                    width: 64,
                    height: 48,
                    gaplessPlayback: true,
                    errorBuilder: (context, error, stack) => icon)
                : icon));
  }
}
