import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/app_notice.dart';
import '../../../app/theme.dart';
import '../../library/application/library_controller.dart';
import '../../library/domain/models.dart';
import '../../library/presentation/artwork_thumbnail.dart';
import '../../library/presentation/duplicate_music_dialog.dart';
import '../../library/presentation/playlist_destination.dart';
import '../../library/presentation/playlist_picker_dialog.dart';
import '../../player/presentation/listening_actions.dart';
import '../../player/presentation/player_scope.dart';
import '../../workspace/presentation/download_action_button.dart';
import '../../workspace/presentation/link_entry_panel.dart';
import '../../workspace/presentation/workspace_components.dart';
import '../application/music_search_controller.dart';
import '../data/music_search_service.dart';
import '../domain/music_search.dart';

/// Músicas → Pesquisar.
class MusicSearchWorkspace extends StatefulWidget {
  const MusicSearchWorkspace(
      {super.key,
      required this.library,
      this.service,
      this.onDownloads,
      this.onOpen});
  final LibraryController library;

  /// Defaults to the library's engine; tests pass a fixture.
  final MusicSearchService? service;
  final VoidCallback? onDownloads;
  final ValueChanged<Collection>? onOpen;
  @override
  State<MusicSearchWorkspace> createState() => _MusicSearchWorkspaceState();
}

class _MusicSearchWorkspaceState extends State<MusicSearchWorkspace> {
  final _query = TextEditingController();
  late final MusicSearchController? _controller = () {
    final service = widget.service ??
        (widget.library.music == null
            ? null
            : MusicSearchService(widget.library.music!.engine));
    return service == null
        ? null
        : MusicSearchController(service, widget.library);
  }();
  bool _downloadAfter = false;

  @override
  void dispose() {
    _controller?.dispose();
    _query.dispose();
    super.dispose();
  }

  Future<void> _notice() async {
    final c = _controller;
    if (mounted && c != null && c.message.isNotEmpty) {
      await showAppNotice(context, message: c.message);
    }
  }

  Future<void> _search() async {
    await _controller!.search(_query.text);
    if (_controller.message != 'Pesquisa cancelada.') await _notice();
  }

  Future<void> _addToPlaylist() async {
    final playlist = await pickPlaylist(context,
        title: 'Adicionar a playlist', search: widget.library.searchPlaylists);
    if (playlist == null || !mounted) return;
    final player = PlayerScope.of(context);
    final download = _downloadAfter;
    final added = await _controller!.addToPlaylist(playlist,
        download: download,
        chooseDuplicate: (conflict) async =>
            mounted ? chooseDuplicateMusic(context, conflict) : null,
        beforeRemoval: player?.discardTracks);
    await _notice();
    if (added && download && mounted) widget.onDownloads?.call();
  }

  Future<void> _newPlaylist() async {
    final choice = await showDialog<(String, String)>(
        context: context,
        builder: (_) => _NewPlaylistDialog(
            name: _controller!.suggestedName,
            defaultRoot: widget.library.outputDirectory,
            displayPath: widget.library.displayPath,
            pickFolder: widget.library.pickDestinationRoot));
    if (choice == null || !mounted) return;
    final download = _downloadAfter;
    final created = await _controller!
        .newPlaylist(choice.$1, root: choice.$2, download: download);
    await _notice();
    if (created == null || !mounted) return;
    if (download) {
      widget.onDownloads?.call();
    } else {
      widget.onOpen?.call(created);
    }
  }

  void _listen(Candidate candidate) {
    final player = PlayerScope.of(context);
    if (player == null) return;
    unawaited(player.listenFound(candidate));
  }

  void _open(Candidate candidate) {
    final page = Uri.tryParse(candidate.pageUrl);
    if (page != null && page.scheme == 'https') {
      unawaited(widget.library.openPage(page));
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = _controller;
    if (c == null) {
      return ListView(primary: false, padding: EdgeInsets.zero, children: [
        LinkEntryPanel(
            title: 'Pesquisar música',
            fieldLabel: 'Música ou artista',
            hintText: 'Nome da música ou do artista',
            controller: _query,
            inputKey: const ValueKey('music-search-query'),
            enabled: false,
            actionLabel: 'Pesquisar',
            actionIcon: Icons.search,
            onAction: null,
            status: 'O motor de busca não está disponível neste dispositivo.'),
      ]);
    }
    return ListenableBuilder(
        listenable: Listenable.merge([c, widget.library]),
        builder: (context, _) =>
            ListView(primary: false, padding: EdgeInsets.zero, children: [
              LinkEntryPanel(
                  title: 'Pesquisar música',
                  fieldLabel: 'Música ou artista',
                  hintText: 'Nome da música ou do artista',
                  controller: _query,
                  inputKey: const ValueKey('music-search-query'),
                  actionKey: const ValueKey('music-search-run'),
                  enabled: !c.busy,
                  onSubmitted: c.busy ? null : (_) => _search(),
                  actionLabel: c.searching ? 'Pesquisando…' : 'Pesquisar',
                  actionIcon: Icons.search,
                  onAction: c.busy ? null : _search,
                  secondaryActions: [
                    if (c.searching)
                      TextButton(
                          onPressed: c.cancel, child: const Text('Cancelar')),
                  ],
                  busy: c.searching,
                  busyLabel: c.searching
                      ? 'Pesquisando em Deezer, YouTube Music, SoundCloud e YouTube…'
                      : null),
              if (c.hasResults || c.failures.isNotEmpty) ...[
                const SizedBox(height: 20),
                _Results(
                    controller: c,
                    downloadAfter: _downloadAfter,
                    onDownloadAfter: (value) =>
                        setState(() => _downloadAfter = value),
                    onAdd: () => unawaited(_addToPlaylist()),
                    onCreate: () => unawaited(_newPlaylist()),
                    onListen: _listen,
                    onOpen: _open),
              ],
            ]));
  }
}

class _Results extends StatelessWidget {
  const _Results(
      {required this.controller,
      required this.downloadAfter,
      required this.onDownloadAfter,
      required this.onAdd,
      required this.onCreate,
      required this.onListen,
      required this.onOpen});
  final MusicSearchController controller;
  final bool downloadAfter;
  final ValueChanged<bool> onDownloadAfter;
  final VoidCallback onAdd, onCreate;
  final ValueChanged<Candidate> onListen, onOpen;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final density = AppDensity.of(context);
    final visible = c.visible;
    final ids = visible.map((r) => r.id).toSet();
    final checked = ids.where(c.selected.contains).length;
    final canAct = !c.busy && c.selected.isNotEmpty;
    final buttonSize = Size(0, density.control);
    final artist = c.artist;
    final rows = <Widget>[];
    SearchSource? section;
    var topHeader = false;
    for (final result in visible) {
      if (result.top && !topHeader) {
        topHeader = true;
        rows.add(_SectionHeader(
            title: 'Mais tocadas de ${artist!.name}',
            count: artist.top.length,
            action: TextButton(
                key: const ValueKey('music-search-select-top'),
                onPressed: c.busy ? null : c.selectTop,
                child: const Text('Selecionar todas'))));
      } else if (!result.top && result.source != section) {
        section = result.source;
        rows.add(_SectionHeader(
            title: result.source.label,
            count: c.results[result.source]?.length ?? 0));
      }
      Widget row({bool listening = false}) => _ResultRow(
          result: result,
          checked: c.selected.contains(result.id),
          enabled: !c.submitting,
          onChanged: (value) => c.select(result, value),
          onListen: () => onListen(result.candidate),
          onOpen: () => onOpen(result.candidate),
          listening: listening);
      final player = PlayerScope.of(context);
      // The row's Ouvir shows its own loading (streams take seconds).
      rows.add(player == null
          ? row()
          : ListenableBuilder(
              listenable: player,
              builder: (context, _) =>
                  row(listening: player.loadingFound(result.candidate))));
    }
    final failed = [
      for (final source in SearchSource.values)
        if ((c.filter == null || c.filter == source) &&
            c.failures[source] != null)
          source
    ];
    return WorkspacePanel(
        key: const ValueKey('music-search-results'),
        padding: EdgeInsets.all(density.panelInset),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (artist != null) ...[
            Row(children: [
              ClipOval(
                  child: ArtworkThumbnail(
                      reference: artist.pictureUrl,
                      size: 52,
                      icon: Icons.person_rounded)),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(artist.name,
                        key: const ValueKey('music-search-artist'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 16, fontWeight: FontWeight.w700)),
                    Text(
                        [
                          'Artista na Deezer',
                          if (artist.fans > 0) '${_count(artist.fans)} fãs',
                        ].join(' · '),
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.muted)),
                  ])),
            ]),
            const SizedBox(height: 14),
          ],
          Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                    key: const ValueKey('music-search-new-playlist'),
                    onPressed: canAct ? onCreate : null,
                    style: FilledButton.styleFrom(
                        visualDensity: VisualDensity.standard,
                        minimumSize: buttonSize),
                    icon: const Icon(Icons.playlist_add_rounded, size: 20),
                    label: const Text('Nova playlist')),
                OutlinedButton.icon(
                    key: const ValueKey('music-search-add'),
                    onPressed: canAct ? onAdd : null,
                    style: OutlinedButton.styleFrom(minimumSize: buttonSize),
                    icon: const Icon(Icons.library_add_rounded, size: 20),
                    label: const Text('Adicionar a playlist')),
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Checkbox(
                      key: const ValueKey('music-search-download-after'),
                      value: downloadAfter,
                      onChanged: c.submitting
                          ? null
                          : (value) => onDownloadAfter(value ?? false)),
                  const Flexible(
                      child: Text('Baixar em seguida',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 13))),
                ]),
                TextButton.icon(
                    key: const ValueKey('music-search-clear'),
                    onPressed: c.busy ? null : c.clear,
                    style: TextButton.styleFrom(
                        foregroundColor: AppColors.accentActive,
                        minimumSize: buttonSize),
                    icon: const Icon(Icons.close_rounded, size: 20),
                    label: const Text('Descartar resultados')),
              ]),
          if (c.submitting) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(
                minHeight: 3,
                color: AppColors.accent,
                backgroundColor: AppColors.accentSoft),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1),
          Wrap(
              spacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(mainAxisSize: MainAxisSize.min, children: [
                  Checkbox(
                      semanticLabel: 'Selecionar todos os resultados',
                      value: ids.isEmpty || checked == 0
                          ? false
                          : checked == ids.length
                              ? true
                              : null,
                      tristate: true,
                      onChanged: ids.isEmpty || c.submitting
                          ? null
                          : (_) => c.selectAll(checked != ids.length)),
                  Flexible(
                      child: Text(
                          c.selected.isEmpty
                              ? '${visible.length} resultados'
                              : '${c.selected.length} selecionadas',
                          key: const ValueKey('music-search-count'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontSize: 12, color: AppColors.muted))),
                ]),
                // Same field as the collection's "Mostrar" filter.
                SizedBox(
                    width: 168,
                    child: DropdownButtonFormField<SearchSource?>(
                        key: ValueKey('music-search-filter-${c.filter?.name}'),
                        initialValue: c.filter,
                        isExpanded: true,
                        style: const TextStyle(
                            fontFamily: 'Manrope',
                            fontSize: 12,
                            color: AppColors.ink),
                        menuMaxHeight: 280,
                        decoration: const InputDecoration(
                            labelText: 'Fonte',
                            contentPadding: EdgeInsets.symmetric(
                                horizontal: 10, vertical: 10)),
                        onChanged: c.setFilter,
                        items: [
                          const DropdownMenuItem(
                              value: null,
                              child: Text('Todas',
                                  overflow: TextOverflow.ellipsis)),
                          for (final source in SearchSource.values)
                            DropdownMenuItem(
                                value: source,
                                child: Text(source.label,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis)),
                        ])),
              ]),
          for (final source in failed)
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text('${source.label}: ${c.failures[source]}',
                    style: const TextStyle(
                        fontSize: 12, color: AppColors.accentActive))),
          if (visible.isEmpty && !c.searching)
            const Padding(
                padding: EdgeInsets.symmetric(vertical: 16),
                child: Text('Nenhum resultado nesta fonte.',
                    style: TextStyle(fontSize: 12, color: AppColors.muted))),
          ...rows,
        ]));
  }

  static String _count(int value) => value >= 1000000
      ? '${(value / 1000000).toStringAsFixed(1).replaceAll('.', ',')} mi'
      : value >= 1000
          ? '${(value / 1000).round()} mil'
          : '$value';
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.count, this.action});
  final String title;
  final int count;
  final Widget? action;

  @override
  Widget build(BuildContext context) => Padding(
      padding: const EdgeInsets.only(top: 14, bottom: 4),
      child: Row(children: [
        Expanded(
            child: Text('$title · $count',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.navigation))),
        if (action != null) action!,
      ]));
}

class _ResultRow extends StatelessWidget {
  const _ResultRow(
      {required this.result,
      required this.checked,
      required this.enabled,
      required this.onChanged,
      required this.onOpen,
      this.onListen,
      this.listening = false});
  final SearchResult result;
  final bool checked, enabled, listening;
  final ValueChanged<bool> onChanged;
  final VoidCallback onOpen;
  final VoidCallback? onListen;

  @override
  Widget build(BuildContext context) {
    final c = result.candidate;
    final details = [
      c.artist,
      if (c.album.isNotEmpty) c.album,
      if (searchDuration(c.durationMs).isNotEmpty) searchDuration(c.durationMs),
      result.source.label,
    ].where((part) => part.isNotEmpty).join(' · ');
    // As in the playlists, only the checkbox changes the selection.
    return DecoratedBox(
        key: ValueKey('music-search-result-${result.id}'),
        decoration: BoxDecoration(
            color: checked ? AppColors.accentSoft.withValues(alpha: .55) : null,
            border: const Border(top: BorderSide(color: AppColors.line))),
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(children: [
              Checkbox(
                  semanticLabel: 'Selecionar ${c.title}',
                  value: checked,
                  onChanged:
                      enabled ? (value) => onChanged(value ?? false) : null),
              ArtworkThumbnail(reference: c.coverUrl, size: 44),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(c.title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                    Text(details,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 12, color: AppColors.muted)),
                  ])),
              if (onListen != null)
                IconButton(
                    key: ValueKey('music-search-listen-${result.id}'),
                    tooltip: listening ? 'Carregando…' : 'Ouvir prévia',
                    onPressed: listening ? null : onListen,
                    icon: LoadingIcon(
                        busy: listening,
                        icon: Icons.play_circle_outline_rounded,
                        color: DownloadActionColors.add,
                        size: 24)),
              IconButton(
                  tooltip: 'Abrir no site',
                  onPressed: onOpen,
                  icon: const Icon(Icons.open_in_new_rounded,
                      size: 18, color: AppColors.secondary)),
            ])));
  }
}

/// Name and location of the new playlist; returns (name, root) or null.
class _NewPlaylistDialog extends StatefulWidget {
  const _NewPlaylistDialog(
      {required this.name,
      required this.defaultRoot,
      required this.displayPath,
      required this.pickFolder});
  final String name, defaultRoot;
  final String Function(String) displayPath;
  final Future<String?> Function() pickFolder;
  @override
  State<_NewPlaylistDialog> createState() => _NewPlaylistDialogState();
}

class _NewPlaylistDialogState extends State<_NewPlaylistDialog> {
  late final _name = TextEditingController(text: widget.name);
  String _root = '';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _valid {
    final value = _name.text.trim();
    return value.isNotEmpty && value.length <= 160;
  }

  void _save() {
    if (_valid) Navigator.pop(context, (_name.text.trim(), _root));
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
          title: const Text('Nova playlist'),
          content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                  child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                    TextField(
                        key: const ValueKey('music-search-playlist-name'),
                        controller: _name,
                        autofocus: true,
                        maxLength: 160,
                        decoration: const InputDecoration(labelText: 'Nome'),
                        onChanged: (_) => setState(() {}),
                        onSubmitted: (_) => _save()),
                    if (widget.defaultRoot.isNotEmpty)
                      DestinationRow(
                          path: widget.displayPath(
                              _root.isEmpty ? widget.defaultRoot : _root),
                          custom: _root.isNotEmpty,
                          onChange: () async {
                            final chosen = await widget.pickFolder();
                            if (chosen != null && mounted) {
                              setState(() => _root = chosen);
                            }
                          },
                          onReset: () => setState(() => _root = '')),
                  ]))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Cancelar')),
            FilledButton(
                key: const ValueKey('music-search-playlist-create'),
                onPressed: _valid ? _save : null,
                child: const Text('Criar playlist')),
          ]);
}
