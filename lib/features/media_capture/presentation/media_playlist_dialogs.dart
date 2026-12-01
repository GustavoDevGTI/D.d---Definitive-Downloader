import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../../organization/presentation/playlist_color_dialog.dart';
import '../domain/media_capture.dart';

/// Color mark of a media playlist, the same used in Downloads.
class MediaPlaylistDot extends StatelessWidget {
  const MediaPlaylistDot(this.color, {super.key, this.size = 10});
  final int color;
  final double size;
  @override
  Widget build(BuildContext context) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: Color(0xFF000000 | color),
          border: Border.all(color: Colors.black26)));
}

/// Asks the name of a new media playlist. Returns null when cancelled.
Future<String?> askMediaPlaylistName(BuildContext context,
    {required String suggestion, required String folderHint}) {
  final name = TextEditingController(text: suggestion);
  return showDialog<String>(
      context: context,
      builder: (context) => StatefulBuilder(builder: (context, setState) {
            final value = name.text.trim();
            final valid = value.isNotEmpty && value.length <= 120;
            void submit() {
              if (valid) Navigator.pop(context, value);
            }

            return AlertDialog(
                title: const Text('Nova playlist de mídias'),
                content: SizedBox(
                    width: 420,
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                              key: const ValueKey('media-playlist-name'),
                              controller: name,
                              autofocus: true,
                              maxLength: 120,
                              decoration:
                                  const InputDecoration(labelText: 'Nome'),
                              onChanged: (_) => setState(() {}),
                              onSubmitted: (_) => submit()),
                          Text(
                              'Os arquivos vão para uma pasta com esse nome em $folderHint.',
                              style: const TextStyle(
                                  fontSize: 12, color: AppColors.muted)),
                        ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar')),
                  FilledButton(
                      key: const ValueKey('media-playlist-create'),
                      onPressed: valid ? submit : null,
                      child: const Text('Criar e baixar')),
                ]);
          }));
}

/// Chooses one of the existing media playlists.
Future<MediaPlaylist?> pickMediaPlaylist(
        BuildContext context, List<MediaPlaylist> playlists) =>
    showDialog<MediaPlaylist>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Adicionar a playlist de mídias'),
                content: SizedBox(
                    width: 420,
                    height: 360,
                    child: playlists.isEmpty
                        ? const Center(
                            child: Text(
                                'Nenhuma playlist de mídias ainda. Use Nova playlist.',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: AppColors.muted)))
                        : ListView.builder(
                            itemCount: playlists.length,
                            itemBuilder: (context, i) {
                              final playlist = playlists[i];
                              return ListTile(
                                  key:
                                      ValueKey('media-playlist-${playlist.id}'),
                                  leading: MediaPlaylistDot(playlist.color,
                                      size: 14),
                                  title: Text(playlist.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis),
                                  subtitle: Text(playlist.folder,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(fontSize: 12)),
                                  onTap: () =>
                                      Navigator.pop(context, playlist));
                            })),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar')),
                ]));

/// Creates or edits a media playlist: name, color and, when creating, the
/// location that receives its folder. [onSave] returns an error or null.
class MediaPlaylistEditor extends StatefulWidget {
  const MediaPlaylistEditor(
      {super.key,
      required this.color,
      required this.usedColors,
      required this.onSave,
      this.playlist,
      this.root = '',
      this.displayPath,
      this.pickFolder});
  final MediaPlaylist? playlist;
  final int color;
  final Set<int> usedColors;
  final String root;
  final String Function(String)? displayPath;

  /// Null hides the location (editing, or Android in this version).
  final Future<String?> Function()? pickFolder;
  final Future<String?> Function(String name, int color, String root) onSave;
  @override
  State<MediaPlaylistEditor> createState() => _MediaPlaylistEditorState();
}

class _MediaPlaylistEditorState extends State<MediaPlaylistEditor> {
  late final _name = TextEditingController(text: widget.playlist?.name ?? '');
  late int _color = widget.color;
  late String _root = widget.root;
  String? _error;
  bool _saving = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  bool get _valid {
    final value = _name.text.trim();
    return value.isNotEmpty && value.length <= 120;
  }

  Future<void> _save() async {
    if (_saving || !_valid) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    final error = await widget.onSave(_name.text.trim(), _color, _root);
    if (!mounted) return;
    if (error == null) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _saving = false;
        _error = error;
      });
    }
  }

  Future<void> _pickColor() async {
    final chosen = await showDialog<int>(
        context: context,
        builder: (_) => PlaylistColorDialog(
            initialColor: _color, usedColors: widget.usedColors));
    if (chosen != null && mounted) setState(() => _color = chosen);
  }

  Future<void> _pickRoot() async {
    final chosen = await widget.pickFolder!();
    if (chosen != null && mounted) setState(() => _root = chosen);
  }

  @override
  Widget build(BuildContext context) {
    final creating = widget.playlist == null;
    final show = widget.displayPath ?? (String path) => path;
    return PopScope(
        canPop: !_saving,
        child: AlertDialog(
            title:
                Text(creating ? 'Nova playlist de mídias' : 'Editar playlist'),
            content: SizedBox(
                width: 420,
                child: SingleChildScrollView(
                    child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                      TextField(
                          key: const ValueKey('media-playlist-editor-name'),
                          controller: _name,
                          autofocus: true,
                          enabled: !_saving,
                          maxLength: 120,
                          decoration: const InputDecoration(labelText: 'Nome'),
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) => unawaited(_save())),
                      ListTile(
                          key: const ValueKey('media-playlist-editor-color'),
                          contentPadding: EdgeInsets.zero,
                          leading: PlaylistColorSwatch(rgb: _color),
                          title: const Text('Cor da playlist'),
                          subtitle: const Text('Usada nas linhas de Downloads'),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: _saving ? null : _pickColor),
                      if (creating && widget.root.isNotEmpty)
                        ListTile(
                            key: const ValueKey('media-playlist-editor-root'),
                            contentPadding: EdgeInsets.zero,
                            leading: const Icon(Icons.folder_outlined,
                                color: AppColors.secondary),
                            title: const Text('Salvar em'),
                            subtitle: Text(
                                '${show(_root)} › pasta com o nome da playlist',
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis),
                            trailing: widget.pickFolder == null
                                ? null
                                : const Icon(Icons.chevron_right),
                            onTap: widget.pickFolder == null || _saving
                                ? null
                                : _pickRoot),
                      if (!creating)
                        const Text(
                            'Renomear não muda a pasta nem os arquivos já salvos.',
                            style: TextStyle(
                                fontSize: 12, color: AppColors.muted)),
                      if (_error != null)
                        Padding(
                            padding: const EdgeInsets.only(top: 12),
                            child: Text(_error!,
                                style: const TextStyle(
                                    color: AppColors.accentActive))),
                    ]))),
            actions: [
              TextButton(
                  onPressed:
                      _saving ? null : () => Navigator.pop(context, false),
                  child: const Text('Cancelar')),
              FilledButton(
                  key: const ValueKey('media-playlist-editor-save'),
                  onPressed: _saving || !_valid ? null : _save,
                  child: Text(_saving
                      ? 'Salvando…'
                      : creating
                          ? 'Criar playlist'
                          : 'Salvar')),
            ]));
  }
}

/// Where to move media: another playlist or out of playlists.
class MediaPlaylistChoice {
  const MediaPlaylistChoice(this.playlist);
  final MediaPlaylist? playlist;
}

Future<MediaPlaylistChoice?> pickMediaDestination(
        BuildContext context, List<MediaPlaylist> playlists,
        {int? current}) =>
    showDialog<MediaPlaylistChoice>(
        context: context,
        builder: (context) => AlertDialog(
                title: const Text('Mover para'),
                content: SizedBox(
                    width: 420,
                    height: 360,
                    child: ListView(children: [
                      if (current != null)
                        ListTile(
                            key: const ValueKey('media-move-none'),
                            leading: const Icon(Icons.perm_media_outlined,
                                color: AppColors.secondary),
                            title: const Text('Sem playlist'),
                            onTap: () => Navigator.pop(
                                context, const MediaPlaylistChoice(null))),
                      for (final playlist in playlists)
                        if (playlist.id != current)
                          ListTile(
                              key: ValueKey('media-move-${playlist.id}'),
                              leading:
                                  MediaPlaylistDot(playlist.color, size: 14),
                              title: Text(playlist.name,
                                  maxLines: 1, overflow: TextOverflow.ellipsis),
                              onTap: () => Navigator.pop(
                                  context, MediaPlaylistChoice(playlist))),
                      const Padding(
                          padding: EdgeInsets.all(12),
                          child: Text(
                              'Arquivos já salvos continuam onde estão. Mídias ainda não baixadas vão para a pasta da playlist escolhida.',
                              style: TextStyle(
                                  fontSize: 12, color: AppColors.muted))),
                    ])),
                actions: [
                  TextButton(
                      onPressed: () => Navigator.pop(context),
                      child: const Text('Cancelar')),
                ]));
