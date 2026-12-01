import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/app_notice.dart';
import '../../../app/theme.dart';
import '../../workspace/presentation/download_action_button.dart';
import '../../workspace/presentation/workspace_components.dart';
import '../application/media_downloads_controller.dart';
import '../domain/media_capture.dart';
import 'media_playlist_dialogs.dart';

/// Vídeos e Fotos → Downloads. Rows of a media playlist take its color;
/// downloads without a playlist keep the normal colors.
class MediaDownloadsWorkspace extends StatefulWidget {
  const MediaDownloadsWorkspace(
      {super.key,
      required this.controller,
      required this.openFolder,
      required this.displayPath,
      this.onCapture});
  final MediaDownloadsController controller;
  final Future<void> Function(String path) openFolder;
  final String Function(String path) displayPath;
  final VoidCallback? onCapture;
  @override
  State<MediaDownloadsWorkspace> createState() =>
      _MediaDownloadsWorkspaceState();
}

/// Filter of the list: every download, only those without a playlist, or one
/// playlist's id.
const _all = -1, _none = 0;

class _MediaDownloadsWorkspaceState extends State<MediaDownloadsWorkspace> {
  final Set<int> _selected = {};
  int _filter = _all;

  MediaDownloadsController get c => widget.controller;

  List<MediaDownload> get _visible => switch (_filter) {
        _all => c.items,
        _none => c.items.where((item) => item.playlistId == null).toList(),
        final id => c.items.where((item) => item.playlistId == id).toList(),
      };

  Future<void> _notice() async {
    if (mounted && c.message.isNotEmpty) {
      await showAppNotice(context, message: c.message);
      c.message = '';
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: c,
      builder: (context, _) {
        // A removed playlist falls back to the whole list.
        if (_filter > 0 && !c.playlists.any((list) => list.id == _filter)) {
          _filter = _all;
        }
        final visible = _visible;
        final ids = visible.map((item) => item.id).toSet();
        _selected.retainAll(c.items.map((item) => item.id));
        final chosen = visible.where((item) => _selected.contains(item.id));
        final retry =
            chosen.where((item) => item.retryable).map((e) => e.id).toList();
        final removable = chosen
            .where((item) => item.status != MediaDownloadStatus.downloading)
            .map((e) => e.id)
            .toList();
        final stopped =
            c.items.any((item) => item.status == MediaDownloadStatus.stopped);
        final allChecked =
            ids.isNotEmpty && ids.every((id) => _selected.contains(id));
        final someChecked = ids.any((id) => _selected.contains(id));
        final folder = chosen.length == 1 ? chosen.single.folder : c.root;
        final page =
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                IconButton.outlined(
                    key: const ValueKey('media-downloads-start'),
                    tooltip: 'Iniciar',
                    onPressed: !c.running && (stopped || c.active > 0)
                        ? () => unawaited(c.resume())
                        : null,
                    style: downloadActionStyle(DownloadActionColors.start),
                    icon: const Icon(Icons.play_arrow_rounded)),
                IconButton.outlined(
                    key: const ValueKey('media-downloads-stop'),
                    tooltip: 'Parar',
                    onPressed: c.running ? () => unawaited(c.stop()) : null,
                    style: downloadActionStyle(DownloadActionColors.stop),
                    icon: const Icon(Icons.stop_rounded)),
                IconButton.outlined(
                    key: const ValueKey('media-downloads-retry'),
                    tooltip: 'Tentar de novo as selecionadas',
                    onPressed:
                        retry.isEmpty ? null : () => unawaited(c.retry(retry)),
                    style: downloadActionStyle(DownloadActionColors.utility),
                    icon: const Icon(Icons.refresh_rounded)),
                IconButton.outlined(
                    key: const ValueKey('media-downloads-remove'),
                    tooltip: 'Remover da lista (os arquivos ficam)',
                    onPressed: removable.isEmpty
                        ? null
                        : () async {
                            await c.remove(removable);
                            await _notice();
                          },
                    style: downloadActionStyle(DownloadActionColors.utility),
                    icon: const Icon(Icons.playlist_remove_rounded)),
                IconButton.outlined(
                    key: const ValueKey('media-downloads-folder'),
                    tooltip: 'Abrir pasta',
                    onPressed: folder.isEmpty
                        ? null
                        : () => unawaited(widget.openFolder(folder)),
                    style: downloadActionStyle(DownloadActionColors.utility),
                    icon: const Icon(Icons.folder_open_outlined)),
                if (widget.onCapture != null)
                  IconButton.outlined(
                      tooltip: 'Capturar mídias',
                      onPressed: widget.onCapture,
                      style: downloadActionStyle(DownloadActionColors.add),
                      icon: const Icon(Icons.add_link_rounded)),
                _PlaylistFilter(
                    value: _filter,
                    playlists: c.playlists,
                    onChanged: (value) => setState(() => _filter = value)),
              ]),
          const SizedBox(height: 12),
          Expanded(
              child: WorkspacePanel(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    _Header(
                        checked: allChecked
                            ? true
                            : someChecked
                                ? null
                                : false,
                        onChanged: ids.isEmpty
                            ? null
                            : (_) => setState(() => allChecked
                                ? _selected.removeAll(ids)
                                : _selected.addAll(ids))),
                    Expanded(
                        child: visible.isEmpty
                            ? const Center(
                                child: Padding(
                                    padding: EdgeInsets.all(24),
                                    child: Text(
                                        'Nenhuma mídia aqui. Analise uma página em Capturar mídias.',
                                        textAlign: TextAlign.center,
                                        style:
                                            TextStyle(color: AppColors.muted))))
                            : ListView.builder(
                                itemCount: visible.length,
                                itemBuilder: (context, i) {
                                  final item = visible[i];
                                  return _Row(
                                      item: item,
                                      index: i,
                                      checked: _selected.contains(item.id),
                                      current: c.currentId == item.id,
                                      controller: c,
                                      displayPath: widget.displayPath,
                                      onOpenFolder: () => unawaited(
                                          widget.openFolder(item.folder)),
                                      onChanged: (value) => setState(() => value
                                          ? _selected.add(item.id)
                                          : _selected.remove(item.id)));
                                })),
                  ]))),
          Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                  '${visible.length} ${visible.length == 1 ? 'mídia' : 'mídias'}'
                  '${c.active > 0 ? ' · ${c.active} na fila' : ''}',
                  textAlign: TextAlign.right,
                  style:
                      const TextStyle(fontSize: 12, color: AppColors.muted))),
        ]);
        // With the keyboard open or a short window, scroll instead of cutting.
        return LayoutBuilder(
            builder: (context, constraints) => constraints.maxHeight >= 320
                ? page
                : SingleChildScrollView(
                    child: SizedBox(height: 320, child: page)));
      });
}

class _PlaylistFilter extends StatelessWidget {
  const _PlaylistFilter(
      {required this.value, required this.playlists, required this.onChanged});
  final int value;
  final List<MediaPlaylist> playlists;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 240),
      child: DropdownButton<int>(
          key: const ValueKey('media-downloads-filter'),
          isExpanded: true,
          value: value,
          underline: const SizedBox.shrink(),
          borderRadius: BorderRadius.circular(8),
          onChanged: (next) => onChanged(next ?? _all),
          items: [
            const DropdownMenuItem(value: _all, child: Text('Todas as mídias')),
            const DropdownMenuItem(value: _none, child: Text('Sem playlist')),
            for (final playlist in playlists)
              DropdownMenuItem(
                  value: playlist.id,
                  child: Row(children: [
                    MediaPlaylistDot(playlist.color),
                    const SizedBox(width: 8),
                    Flexible(
                        child: Text(playlist.name,
                            maxLines: 1, overflow: TextOverflow.ellipsis)),
                  ])),
          ]));
}

class _Header extends StatelessWidget {
  const _Header({required this.checked, required this.onChanged});
  final bool? checked;
  final ValueChanged<bool?>? onChanged;

  @override
  Widget build(BuildContext context) => Container(
      color: AppColors.navigation,
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
      child: LayoutBuilder(
          builder: (context, constraints) => Row(children: [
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
                        semanticLabel: 'Selecionar todas as mídias da lista',
                        value: checked,
                        tristate: true,
                        onChanged: onChanged)),
                const Expanded(
                    child: Text('Nome',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w600))),
                if (constraints.maxWidth >= _narrow) ...[
                  const SizedBox(
                      width: 150,
                      child: Text('Status',
                          style: TextStyle(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.w600))),
                  const SizedBox(width: 44),
                ],
              ])));
}

/// Below this width the status goes under the name.
const _narrow = 480.0;

class _Row extends StatelessWidget {
  const _Row(
      {required this.item,
      required this.index,
      required this.checked,
      required this.current,
      required this.controller,
      required this.displayPath,
      required this.onOpenFolder,
      required this.onChanged});
  final MediaDownload item;
  final int index;
  final bool checked, current;
  final MediaDownloadsController controller;
  final String Function(String) displayPath;
  final VoidCallback onOpenFolder;
  final ValueChanged<bool> onChanged;

  String _status() {
    switch (item.status) {
      case MediaDownloadStatus.queued:
        return 'Na fila';
      case MediaDownloadStatus.downloading:
        final progress = current ? controller.progress : null;
        if (progress == null) return 'Recebendo…';
        final total = progress.total;
        return total != null && total > 0
            ? 'Recebendo ${(progress.received * 100 / total).clamp(0, 100).round()}%'
            : 'Recebendo ${formatMediaBytes(progress.received)}';
      case MediaDownloadStatus.completed:
        return item.bytes == null
            ? 'Concluído'
            : 'Concluído · ${formatMediaBytes(item.bytes!)}';
      case MediaDownloadStatus.failed:
        return 'Erro';
      case MediaDownloadStatus.stopped:
        return 'Parado';
    }
  }

  @override
  Widget build(BuildContext context) {
    final rgb = item.playlistColor;
    final accent = rgb == null ? null : Color(0xFF000000 | rgb);
    final background = accent != null
        ? Color.alphaBlend(
            accent.withAlpha(checked ? 64 : (index.isOdd ? 35 : 24)),
            Colors.white)
        : checked
            ? AppColors.accentSoft
            : index.isOdd
                ? Color.alphaBlend(
                    AppColors.accentSoft.withAlpha(100), Colors.white)
                : Colors.white;
    final progress = current ? controller.progress : null;
    final fraction = progress?.total != null && progress!.total! > 0
        ? (progress.received / progress.total!).clamp(0.0, 1.0)
        : null;
    final resolution = mediaResolutionLabel(item.width, item.height);
    final origin = [
      if (item.playlistName.isNotEmpty) item.playlistName else 'Sem playlist',
      item.host,
      if (item.status != MediaDownloadStatus.completed && item.maxHeight > 0)
        'até ${mediaLimitLabel(item.maxHeight)}'
      else if (resolution.isNotEmpty)
        resolution,
    ].join(' · ');
    final status = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Tooltip(
              message: item.error.isNotEmpty ? item.error : item.note,
              child: Text(_status(),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                      fontSize: 12,
                      color: item.status == MediaDownloadStatus.failed
                          ? AppColors.accentActive
                          : AppColors.ink))),
          if (item.status == MediaDownloadStatus.downloading) ...[
            const SizedBox(height: 4),
            LinearProgressIndicator(
                value: fraction,
                minHeight: 3,
                color: accent ?? AppColors.accent,
                backgroundColor: AppColors.accentSoft),
          ],
        ]);
    return Container(
        key: ValueKey('media-download-${item.id}'),
        decoration: BoxDecoration(
            color: background,
            border: Border(
                left: accent == null
                    ? BorderSide.none
                    : BorderSide(color: accent, width: 3),
                bottom: const BorderSide(color: AppColors.line))),
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: LayoutBuilder(builder: (context, constraints) {
          final narrow = constraints.maxWidth < _narrow;
          return Row(children: [
            Checkbox(
                semanticLabel: 'Selecionar ${item.title}',
                value: checked,
                onChanged: (value) => onChanged(value ?? false)),
            Icon(
                item.kind == MediaKind.video
                    ? Icons.movie_outlined
                    : Icons.image_outlined,
                size: 20,
                color: accent ?? AppColors.secondary),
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
                  Row(children: [
                    if (rgb != null) ...[
                      MediaPlaylistDot(rgb, size: 8),
                      const SizedBox(width: 4),
                    ],
                    Expanded(
                        child: Tooltip(
                            message: displayPath(item.localPath.isNotEmpty
                                ? item.localPath
                                : item.folder),
                            child: Text(origin,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontSize: 11, color: AppColors.muted)))),
                  ]),
                  if (narrow) ...[const SizedBox(height: 2), status],
                ])),
            if (!narrow) SizedBox(width: 150, child: status),
            SizedBox(
                width: 44,
                child: item.status == MediaDownloadStatus.completed
                    ? IconButton(
                        tooltip: 'Abrir pasta',
                        onPressed: onOpenFolder,
                        icon: const Icon(Icons.folder_open_outlined,
                            size: 18, color: AppColors.secondary))
                    : null),
          ]);
        }));
  }
}
