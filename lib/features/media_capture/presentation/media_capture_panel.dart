import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/app_notice.dart';
import '../../../app/theme.dart';
import '../../audio_capture/presentation/capture_login_dialog.dart';
import '../../library/domain/models.dart' show formatDuration;
import '../../library/presentation/playlist_destination.dart';
import '../../workspace/presentation/download_action_button.dart';
import '../../workspace/presentation/link_entry_panel.dart';
import '../../workspace/presentation/workspace_components.dart';
import '../application/media_capture_controller.dart';
import '../application/media_downloads_controller.dart';
import '../data/link_notice.dart';
import '../data/media_previews.dart';
import '../data/shared_media_links.dart';
import '../domain/media_capture.dart';
import 'link_notice_popup.dart';
import 'media_playlist_dialogs.dart';
import 'media_thumbnail.dart';

/// Vídeos e Fotos → Capturar mídias.
class MediaCapturePanel extends StatefulWidget {
  const MediaCapturePanel(
      {super.key,
      required this.downloads,
      required this.pickFolder,
      required this.displayPath,
      this.previews,
      this.notice = const LinkNotice(),
      this.shared,
      this.onDownloads,
      this.onOpenPage});
  final MediaDownloadsController downloads;
  final Future<String?> Function() pickFolder;
  final String Function(String path) displayPath;
  final MediaPreviews? previews;
  final LinkNotice notice;
  final SharedMediaLinks? shared;
  final VoidCallback? onDownloads;
  final void Function(Uri page)? onOpenPage;
  @override
  State<MediaCapturePanel> createState() => _MediaCapturePanelState();
}

class _MediaCapturePanelState extends State<MediaCapturePanel> {
  final _url = TextEditingController();
  late final _previews = widget.previews ?? MediaPreviews();
  late final _controller = MediaCaptureController(widget.downloads,
      notice: widget.notice, shared: widget.shared)
    ..requestLogin = (platform, verify) async =>
        mounted ? showCaptureLogin(context, platform, verify) : null;
  final _popup = LinkNoticePopup();
  int _shownNotice = 0;

  @override
  void initState() {
    super.initState();
    _controller.addListener(_showNotice);
  }

  /// The app's own notice, when the system did not show one.
  void _showNotice() {
    if (_controller.noticeRevision == _shownNotice || !mounted) return;
    _shownNotice = _controller.noticeRevision;
    _popup.show(context, _controller.noticeTitle, _controller.noticeBody);
  }

  @override
  void dispose() {
    _controller.removeListener(_showNotice);
    _popup.hide();
    _controller.dispose();
    _url.dispose();
    super.dispose();
  }

  Future<void> _notice() async {
    if (mounted && _controller.message.isNotEmpty) {
      await showAppNotice(context, message: _controller.message);
    }
  }

  Future<void> _analyze() async {
    final url = _url.text;
    await _controller.analyze(url);
    if (_controller.message != 'Análise cancelada.') await _notice();
    if (_controller.message.isEmpty) _url.clear();
  }

  Future<void> _queued(Future<bool> action) async {
    final ok = await action;
    if (!mounted) return;
    await _notice();
    if (ok && !_controller.hasItems) widget.onDownloads?.call();
  }

  Future<void> _newPlaylist() async {
    final name = await askMediaPlaylistName(context,
        suggestion: _controller.suggestedPlaylistName(),
        folderHint: widget.displayPath(_controller.root));
    if (name == null || !mounted) return;
    await _queued(_controller.downloadToNewPlaylist(name));
  }

  Future<void> _download() async {
    final target = widget.downloads.captureTarget;
    await _queued(target == null
        ? _controller.download()
        : _controller.downloadToPlaylist(target));
  }

  Future<void> _addToPlaylist() async {
    final playlist =
        await pickMediaPlaylist(context, widget.downloads.playlists);
    if (playlist == null || !mounted) return;
    await _queued(_controller.downloadToPlaylist(playlist));
  }

  Future<void> _folderForThisCapture() async {
    final chosen = await widget.pickFolder();
    if (chosen != null) _controller.useFolderForThisCapture(chosen);
  }

  Future<void> _defaultFolder() async {
    final chosen = await widget.pickFolder();
    if (chosen == null) return;
    await widget.downloads.setDefaultRoot(chosen);
    if (mounted) {
      await showAppNotice(context,
          message:
              'Pasta padrão das mídias: ${widget.displayPath(widget.downloads.root)}');
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: Listenable.merge([_controller, widget.downloads]),
      builder: (context, _) {
        final c = _controller;
        return ListView(primary: false, padding: EdgeInsets.zero, children: [
          LinkEntryPanel(
              title: 'Capturar mídias',
              fieldLabel: 'Endereço da página',
              hintText: 'https://exemplo.com/galeria',
              controller: _url,
              inputKey: const ValueKey('capture-url-media'),
              actionKey: const ValueKey('capture-analyze-media'),
              enabled: !c.busy,
              onSubmitted: c.busy ? null : (_) => _analyze(),
              actionLabel: c.analyzing ? 'Analisando…' : 'Analisar link',
              actionIcon: Icons.search,
              onAction: c.available && !c.busy ? _analyze : null,
              secondaryActions: [
                if (c.analyzing)
                  TextButton(
                      onPressed: c.cancel,
                      child: const Text('Cancelar análise')),
                if (c.grabbing)
                  FilledButton.icon(
                      key: const ValueKey('link-grabber-stop'),
                      onPressed: c.stopGrabbing,
                      style: FilledButton.styleFrom(
                          backgroundColor: DownloadActionColors.stop,
                          foregroundColor: Colors.white),
                      icon: const Icon(Icons.stop_rounded, size: 18),
                      label: const Text('Parar captura de links'))
                else
                  OutlinedButton.icon(
                      key: const ValueKey('link-grabber-start'),
                      onPressed: c.available
                          ? () => unawaited(c.startGrabbing())
                          : null,
                      icon:
                          const Icon(Icons.content_paste_go_rounded, size: 18),
                      label: const Text('Capturar links')),
              ],
              busy: c.analyzing,
              busyLabel: c.analyzing ? c.stage : null,
              status: c.available
                  ? null
                  : 'O motor de captura não está disponível neste dispositivo.'),
          if (c.grabbing || c.grabbed.isNotEmpty) ...[
            const SizedBox(height: 20),
            _GrabbedLinks(controller: c),
          ],
          if (c.hasItems) ...[
            const SizedBox(height: 20),
            _MediaResult(
                controller: c,
                previews: _previews,
                displayPath: widget.displayPath,
                canChooseFolder: widget.downloads.canChooseFolder,
                target: widget.downloads.captureTarget,
                onClearTarget: () => widget.downloads.captureInto(null),
                onDownload: () => unawaited(_download()),
                onNewPlaylist: () => unawaited(_newPlaylist()),
                onAddToPlaylist: () => unawaited(_addToPlaylist()),
                onFolderForThisCapture: () =>
                    unawaited(_folderForThisCapture()),
                onDefaultFolder: () => unawaited(_defaultFolder()),
                onOpenPage: widget.onOpenPage),
          ],
        ]);
      });
}

class _GrabbedLinks extends StatelessWidget {
  const _GrabbedLinks({required this.controller});
  final MediaCaptureController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final density = AppDensity.of(context);
    return WorkspacePanel(
        key: const ValueKey('link-grabber'),
        padding: EdgeInsets.all(density.panelInset),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(
                c.grabbing
                    ? Icons.content_paste_search_rounded
                    : Icons.content_paste_off_rounded,
                color: c.grabbing ? AppColors.accent : AppColors.secondary),
            const SizedBox(width: 10),
            Expanded(
                child: Text(
                    !c.grabbing
                        ? 'Captura de links desligada.'
                        : c.shared == null
                            ? 'Captura de links ligada: copie links em qualquer lugar.'
                            : c.captureNotification
                                ? 'Captura ligada. Fora do app, toque em Capturar link copiado na notificação ou compartilhe com Capturar mídias (D.d).'
                                : 'Captura ligada. Fora do app, compartilhe com Capturar mídias (D.d). Permita notificações para ter o botão Capturar link copiado.',
                    key: const ValueKey('link-grabber-state'),
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w600))),
            if (c.grabbed.isNotEmpty)
              TextButton(
                  onPressed: c.forgetGrabbed, child: const Text('Limpar')),
          ]),
          if (c.grabbed.isNotEmpty)
            Padding(
                padding: const EdgeInsets.only(top: 4, left: 34),
                child: Text(_queueSummary(c),
                    key: const ValueKey('link-grabber-summary'),
                    style:
                        const TextStyle(fontSize: 12, color: AppColors.muted))),
          for (final link in c.grabbed.reversed.take(12))
            Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Row(children: [
                  SizedBox(
                      width: 20,
                      child: switch (link.state) {
                        GrabbedLinkState.analyzing => const SizedBox.square(
                            dimension: 14,
                            child: CircularProgressIndicator(strokeWidth: 2)),
                        GrabbedLinkState.done => const Icon(Icons.check_rounded,
                            size: 16, color: AppColors.success),
                        GrabbedLinkState.failed => const Icon(
                            Icons.error_outline_rounded,
                            size: 16,
                            color: AppColors.accentActive),
                        GrabbedLinkState.waiting => const Icon(
                            Icons.schedule_rounded,
                            size: 16,
                            color: AppColors.muted),
                      }),
                  const SizedBox(width: 8),
                  Expanded(
                      child: Tooltip(
                          message: link.url.toString(),
                          child: Text(link.url.toString(),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12)))),
                  if (link.detail.isNotEmpty) ...[
                    const SizedBox(width: 8),
                    Flexible(
                        child: Text(link.detail,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.muted))),
                  ],
                ])),
        ]));
  }
}

String _queueSummary(MediaCaptureController c) {
  int count(GrabbedLinkState state) =>
      c.grabbed.where((link) => link.state == state).length;
  final analyzing = count(GrabbedLinkState.analyzing),
      waiting = count(GrabbedLinkState.waiting),
      done = count(GrabbedLinkState.done),
      failed = count(GrabbedLinkState.failed);
  return [
    if (analyzing > 0) 'analisando $analyzing',
    if (waiting > 0) '$waiting na fila',
    if (done > 0) done == 1 ? '1 pronto' : '$done prontos',
    if (failed > 0) failed == 1 ? '1 com erro' : '$failed com erro',
  ].join(' · ');
}

class _MediaResult extends StatelessWidget {
  const _MediaResult(
      {required this.controller,
      required this.previews,
      required this.displayPath,
      required this.canChooseFolder,
      required this.onDownload,
      required this.onNewPlaylist,
      required this.onAddToPlaylist,
      required this.onFolderForThisCapture,
      required this.onDefaultFolder,
      required this.onClearTarget,
      this.target,
      this.onOpenPage});
  final MediaCaptureController controller;
  final MediaPreviews previews;
  final String Function(String) displayPath;
  final bool canChooseFolder;
  final MediaPlaylist? target;
  final VoidCallback onClearTarget;
  final VoidCallback onDownload,
      onNewPlaylist,
      onAddToPlaylist,
      onFolderForThisCapture,
      onDefaultFolder;
  final void Function(Uri page)? onOpenPage;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final density = AppDensity.of(context);
    final items = c.items;
    final count = items.length;
    final selected = c.selected.length;
    final photos = items.where((item) => item.kind == MediaKind.image).length;
    final videos = count - photos;
    final canAct = !c.busy && selected > 0;
    final buttonSize = Size(0, density.control);
    final title = c.pages.length == 1
        ? c.pages.single.title
        : '${c.pages.length} páginas';
    final summary = [
      if (photos > 0) photos == 1 ? '1 foto' : '$photos fotos',
      if (videos > 0) videos == 1 ? '1 vídeo' : '$videos vídeos',
      if (c.pages.length == 1) Uri.parse(c.pages.single.url).host,
    ].join(' · ');
    return WorkspacePanel(
        key: const ValueKey('media-capture-result'),
        padding: EdgeInsets.all(density.panelInset),
        child:
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                    color: AppColors.accentSoft,
                    borderRadius: BorderRadius.circular(density.radius)),
                child: const Icon(Icons.perm_media_outlined,
                    color: AppColors.accent)),
            const SizedBox(width: 12),
            Expanded(
                child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                  Text(title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 15, fontWeight: FontWeight.w600)),
                  const SizedBox(height: 4),
                  Text(summary,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.muted)),
                ])),
            IconButton(
                key: const ValueKey('media-capture-clear'),
                tooltip: 'Descartar análise',
                onPressed: c.busy ? null : c.clear,
                icon: const Icon(Icons.close, color: AppColors.secondary)),
          ]),
          const SizedBox(height: 14),
          if (target != null)
            Row(children: [
              MediaPlaylistDot(target!.color, size: 14),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(
                      'Vai para a playlist “${target!.name}” · ${displayPath(target!.folder)}',
                      key: const ValueKey('media-capture-target'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, fontWeight: FontWeight.w600))),
              TextButton(
                  onPressed: c.busy ? null : onClearTarget,
                  child: const Text('Sem playlist')),
            ])
          else if (canChooseFolder)
            DestinationRow(
                path: displayPath(c.destinationPreview),
                custom: c.destinationRoot.isNotEmpty,
                enabled: !c.busy,
                onChange: onFolderForThisCapture,
                onReset: c.useDefaultFolder)
          else
            Row(children: [
              const Icon(Icons.folder_outlined,
                  size: 20, color: AppColors.secondary),
              const SizedBox(width: 10),
              Expanded(
                  child: Text(displayPath(c.destinationPreview),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 12))),
            ]),
          if (canChooseFolder && target == null)
            Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                    key: const ValueKey('media-default-folder'),
                    onPressed: c.busy ? null : onDefaultFolder,
                    icon: const Icon(Icons.drive_folder_upload_outlined,
                        size: 18),
                    label: const Text('Alterar pasta padrão'))),
          const SizedBox(height: 8),
          _ResolutionPicker(
              value: c.maxHeight, enabled: !c.busy, onChanged: c.setMaxHeight),
          const SizedBox(height: 8),
          Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                FilledButton.icon(
                    key: const ValueKey('media-download-selected'),
                    onPressed: canAct ? onDownload : null,
                    style: FilledButton.styleFrom(
                        backgroundColor: DownloadActionColors.start,
                        foregroundColor: Colors.white,
                        visualDensity: VisualDensity.standard,
                        minimumSize: buttonSize),
                    icon: const Icon(Icons.download_rounded, size: 20),
                    label: Text(selected > 1 ? 'Baixar $selected' : 'Baixar')),
                if (target == null) ...[
                  OutlinedButton.icon(
                      key: const ValueKey('media-new-playlist'),
                      onPressed: canAct ? onNewPlaylist : null,
                      style: OutlinedButton.styleFrom(minimumSize: buttonSize),
                      icon: const Icon(Icons.playlist_add_rounded, size: 20),
                      label: const Text('Nova playlist de mídias')),
                  OutlinedButton.icon(
                      key: const ValueKey('media-add-playlist'),
                      onPressed: canAct ? onAddToPlaylist : null,
                      style: OutlinedButton.styleFrom(minimumSize: buttonSize),
                      icon: const Icon(Icons.video_library_outlined, size: 20),
                      label: const Text('Adicionar a playlist')),
                ],
                TextButton.icon(
                    key: const ValueKey('media-discard-selected'),
                    onPressed: canAct ? c.discardSelected : null,
                    style: TextButton.styleFrom(
                        foregroundColor: AppColors.accentActive,
                        minimumSize: buttonSize),
                    icon: const Icon(Icons.delete_outline_rounded, size: 20),
                    label: const Text('Descartar selecionados')),
              ]),
          if (c.submitting) ...[
            const SizedBox(height: 12),
            const LinearProgressIndicator(
                minHeight: 3,
                color: AppColors.accent,
                backgroundColor: AppColors.accentSoft),
          ],
          if (c.pages.any((page) => page.truncated)) ...[
            const SizedBox(height: 10),
            const Text(
                'A página tem mais mídias do que o limite de uma análise. Use um link mais específico para as demais.',
                style: TextStyle(fontSize: 12, color: AppColors.muted)),
          ],
          const SizedBox(height: 12),
          const Divider(height: 1),
          Wrap(crossAxisAlignment: WrapCrossAlignment.center, children: [
            Row(mainAxisSize: MainAxisSize.min, children: [
              Checkbox(
                  semanticLabel: 'Selecionar todas as mídias',
                  value: selected == count
                      ? true
                      : selected == 0
                          ? false
                          : null,
                  tristate: true,
                  onChanged:
                      c.busy ? null : (_) => c.selectAll(selected != count)),
              Flexible(
                  child: Text('$selected de $count selecionadas',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 12, color: AppColors.muted))),
            ]),
            if (photos > 0 && videos > 0) ...[
              TextButton(
                  onPressed:
                      c.busy ? null : () => c.selectKind(MediaKind.image),
                  child: const Text('Só fotos')),
              TextButton(
                  onPressed:
                      c.busy ? null : () => c.selectKind(MediaKind.video),
                  child: const Text('Só vídeos')),
            ],
          ]),
          for (final item in items)
            _MediaRow(
                item: item,
                controller: c,
                previews: previews,
                onOpenPage: onOpenPage),
        ]));
  }
}

class _MediaRow extends StatelessWidget {
  const _MediaRow(
      {required this.item,
      required this.controller,
      required this.previews,
      this.onOpenPage});
  final CapturedMedia item;
  final MediaCaptureController controller;
  final MediaPreviews previews;
  final void Function(Uri page)? onOpenPage;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final checked = c.selected.contains(item.id);
    final own = item.resolution;
    final plan = item.plan(c.maxHeight);
    final resolution = own == 0
        ? (c.maxHeight > 0 ? 'até ${mediaLimitLabel(c.maxHeight)}' : '')
        : plan.height == own
            ? mediaLimitLabel(own)
            : '${mediaLimitLabel(own)} → ${mediaLimitLabel(plan.height)}';
    final details = [
      item.kind == MediaKind.video ? 'Vídeo' : 'Foto',
      if (resolution.isNotEmpty) resolution,
      if (plan.bytes > 0) '~${formatMediaBytes(plan.bytes)}',
      if (item.durationMs > 0) formatDuration(item.durationMs),
      Uri.parse(item.pageUrl).host,
    ].join(' · ');
    final pixels = item.width > 0 && item.height > 0
        ? '${item.width}×${item.height}\n'
        : '';
    final page = Uri.parse(item.pageUrl);
    // As in the playlists, only the checkbox changes the selection.
    return DecoratedBox(
        key: ValueKey('captured-media-${item.id}'),
        decoration: BoxDecoration(
            color: checked ? AppColors.accentSoft.withValues(alpha: .55) : null,
            border: const Border(top: BorderSide(color: AppColors.line))),
        child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Row(children: [
              Checkbox(
                  semanticLabel: 'Selecionar ${item.title}',
                  value: checked,
                  onChanged: c.busy
                      ? null
                      : (value) => c.select(item.id, value ?? false)),
              MediaThumbnail(
                  previews: previews,
                  url: item.preview,
                  pageUrl: item.pageUrl,
                  kind: item.kind),
              const SizedBox(width: 12),
              Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                    Text(item.title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            fontSize: 13, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Tooltip(
                        message: '$pixels${item.url}',
                        child: Text(details,
                            key: ValueKey('captured-media-details-${item.id}'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: AppColors.muted))),
                  ])),
              if (page.scheme == 'https' && onOpenPage != null)
                IconButton(
                    tooltip: 'Abrir página',
                    onPressed: () => onOpenPage!(page),
                    icon: const Icon(Icons.open_in_new_rounded,
                        size: 18, color: AppColors.secondary)),
              IconButton(
                  key: ValueKey('captured-media-discard-${item.id}'),
                  tooltip: 'Descartar',
                  onPressed: c.busy ? null : () => c.discard(item.id),
                  icon: const Icon(Icons.close_rounded,
                      size: 18, color: AppColors.secondary)),
            ])));
  }
}

/// Resolution limit for the next downloads: Original or 4K down to 144p.
class _ResolutionPicker extends StatelessWidget {
  const _ResolutionPicker(
      {required this.value, required this.enabled, required this.onChanged});
  final int value;
  final bool enabled;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) =>
      Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Row(children: [
              const Icon(Icons.high_quality_outlined,
                  size: 20, color: AppColors.secondary),
              const SizedBox(width: 8),
              const Text('Resolução', style: TextStyle(fontSize: 13)),
              const SizedBox(width: 10),
              Expanded(
                  child: DropdownButton<int>(
                      key: const ValueKey('media-resolution'),
                      value: value,
                      isExpanded: true,
                      underline: const SizedBox.shrink(),
                      borderRadius: BorderRadius.circular(8),
                      onChanged:
                          enabled ? (next) => onChanged(next ?? 0) : null,
                      items: [
                    for (final option in [0, ...mediaLimits])
                      DropdownMenuItem(
                          value: option,
                          child: Text(
                              option == 0
                                  ? 'Original (maior disponível)'
                                  : mediaLimitLabel(option),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis)),
                  ])),
            ])),
        if (value > 0)
          const Text('Menor resolução, arquivo menor.',
              style: TextStyle(fontSize: 12, color: AppColors.muted)),
      ]);
}
