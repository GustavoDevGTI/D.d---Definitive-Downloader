import 'dart:async';
import 'package:flutter/material.dart';
import '../../../app/theme.dart';
import '../../library/domain/models.dart';
import '../application/music_player_controller.dart';
import 'player_scope.dart';

/// The icon of an action that can make the user wait (Ouvir, play): while
/// [busy] it becomes a progress indicator of the same size, so the click
/// visibly started something. Rule: any wait of seconds shows progress.
class LoadingIcon extends StatelessWidget {
  const LoadingIcon(
      {super.key,
      required this.busy,
      required this.icon,
      this.color,
      this.size = 18});
  final bool busy;
  final IconData icon;
  final Color? color;
  final double size;
  @override
  Widget build(BuildContext context) => busy
      ? SizedBox.square(
          dimension: size,
          child: Padding(
              padding: EdgeInsets.all(size * .14),
              child: CircularProgressIndicator(
                  key: const ValueKey('loading-icon-progress'),
                  strokeWidth: 2,
                  color: color ?? IconTheme.of(context).color)))
      : Icon(icon, color: color, size: size);
}

class ListeningActions extends StatelessWidget {
  const ListeningActions(
      {super.key, required this.track, this.candidate, this.accent});
  final Track track;
  final Candidate? candidate;
  final Color? accent;
  @override
  Widget build(BuildContext context) {
    final player = PlayerScope.of(context);
    if (player == null) return const SizedBox.shrink();
    final ink = accent ?? AppColors.accentActive;
    final version = candidate;
    final reference = version == null
        ? player.library.referenceFor(track)
        : player.library.referenceForCandidate(version);
    final listen = version == null
        ? player.canListenTrack(track)
        : player.canListenCandidate(track, version);
    // Rebuilds with the player, so this button shows its own loading.
    return ListenableBuilder(
        listenable: player,
        builder: (context, _) =>
            _actions(context, player, ink, version, reference, listen));
  }

  Widget _actions(BuildContext context, MusicPlayerController player, Color ink,
      Candidate? version, String reference, bool listen) {
    final busy = version == null
        ? player.loadingTrack(track)
        : player.loadingCandidate(track, version);
    Widget action(String label, IconData icon, VoidCallback onPressed) =>
        IconButton(
            tooltip: label,
            onPressed: onPressed,
            style: IconButton.styleFrom(
                foregroundColor: ink,
                hoverColor:
                    accent == null ? AppColors.accentSoft : ink.withAlpha(24),
                minimumSize: Size.square(AppDensity.of(context).control),
                fixedSize: Size.square(AppDensity.of(context).control),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                padding: const EdgeInsets.all(6),
                shape: RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.circular(AppDensity.of(context).radius))),
            icon: Icon(icon, size: AppDensity.of(context).icon));
    return Wrap(
        spacing: 3,
        alignment: WrapAlignment.start,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (listen)
            TextButton.icon(
                style: TextButton.styleFrom(
                    foregroundColor: ink,
                    minimumSize: Size(0, AppDensity.of(context).control),
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    fixedSize: Size.fromHeight(AppDensity.of(context).control),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    textStyle:
                        const TextStyle(fontFamily: 'Manrope', fontSize: 12)),
                icon: LoadingIcon(
                    busy: busy, icon: Icons.play_arrow_rounded, color: ink),
                label: Text(busy
                    ? 'Carregando…'
                    : version == null
                        ? player.trackListenLabel(track)
                        : player.candidateListenLabel(track, version)),
                onPressed: busy
                    ? null
                    : () => unawaited(version == null
                        ? player.listenTrack(track)
                        : player.listenCandidate(track, version))),
          if (reference.isNotEmpty) ...[
            action('Abrir referência', Icons.open_in_new_rounded,
                () => unawaited(player.openReference(reference))),
            action('Copiar link', Icons.copy_rounded,
                () => unawaited(player.copyReference(reference))),
          ],
        ]);
  }
}
