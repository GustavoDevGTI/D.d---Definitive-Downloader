import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:path/path.dart' as p;
import '../downloads/transfer_progress.dart';
import '../downloads/download_cancellation.dart';

abstract interface class MusicEngine {
  bool get available;
  Future<Map<String, dynamic>> call(Map<String, dynamic> request,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress});
}

/// An engine that can start workers ahead of the requests.
abstract interface class WarmMusicEngine {
  /// Starts the spare workers, if there are none yet.
  void warm();
}

/// A worker started with `--warm`: it imported the providers and waits for
/// its request. Its stderr is drained from the start so it never blocks.
class _Spare {
  _Spare(this.process) : errors = process.stderr.drain<void>() {
    unawaited(process.exitCode.then((_) => exited = true));
  }
  final Process process;
  final Future<void> errors;
  var exited = false;
}

class WindowsMusicEngine implements MusicEngine, WarmMusicEngine {
  WindowsMusicEngine._(this.executable, this.available);
  final String executable;
  @override
  final bool available;

  /// Searches run in parallel (Pesquisar asks several sources at once).
  static const spareCount = 2;
  final _spares = <_Spare>[];
  var _warming = 0;

  @override
  void warm() {
    if (!available) return;
    while (_spares.length + _warming < spareCount) {
      _warming++;
      unawaited(Process.start(executable, const ['--warm'], runInShell: false)
          .then((process) => _spares.add(_Spare(process)), onError: (Object _) {
        /* The next request starts its own. */
      }).whenComplete(() => _warming--));
    }
  }

  _Spare? _takeSpare() {
    while (_spares.isNotEmpty) {
      final spare = _spares.removeAt(0);
      if (!spare.exited) return spare;
    }
    return null;
  }

  static Future<WindowsMusicEngine> load(String executable) async =>
      WindowsMusicEngine._(
          executable, Platform.isWindows && await File(executable).exists());

  static Future<WindowsMusicEngine> installed() => load(p.join(
      p.dirname(Platform.resolvedExecutable),
      'music_engine',
      'dd_music_worker.exe'));

  @override
  Future<Map<String, dynamic>> call(Map<String, dynamic> request,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress}) async {
    if (!available || !await File(executable).exists()) {
      throw const FormatException(
          'O motor musical não está instalado nesta plataforma.');
    }
    final payload = jsonEncode(request);
    if (utf8.encode(payload).length > 32768) {
      throw const FormatException('Requisição musical excedeu o limite.');
    }
    cancellation?.check();
    // A spare already imported the providers; otherwise start a cold worker.
    final spare = _takeSpare();
    final process = spare?.process ??
        await Process.start(executable, const [], runInShell: false);
    final result = Completer<Map<String, dynamic>>();
    var bytes = 0;
    var terminating = false;
    var timedOut = false;
    var pauseSent = false;
    var controlsOpen = engineTransfer(request['operation']);
    var elapsed = Duration.zero;
    final clock = Stopwatch()..start();
    var lastTick = Duration.zero;
    Future<void> stop() async {
      if (terminating) return;
      terminating = true;
      // Kill only this owned worker and its FFmpeg descendants.
      await Process.run('taskkill.exe', ['/PID', '${process.pid}', '/T', '/F']);
      process.kill();
    }

    final timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      final now = clock.elapsed;
      if (cancellation?.pauseMode != true) elapsed += now - lastTick;
      lastTick = now;
      final limit = engineTimeLimit(request['operation']);
      if (elapsed >= limit) {
        timedOut = true;
        unawaited(stop());
      }
      if (cancellation?.cancelled == true) {
        unawaited(stop());
      } else if (controlsOpen &&
          !terminating &&
          pauseSent != (cancellation?.pauseMode == true)) {
        pauseSent = cancellation?.pauseMode == true;
        try {
          process.stdin
              .writeln(jsonEncode({'control': 'pause', 'enabled': pauseSent}));
          unawaited(process.stdin.flush().catchError((Object _) {
            controlsOpen = false;
          }));
        } catch (_) {
          controlsOpen = false;
        }
      }
    });
    final errors = spare?.errors ?? process.stderr.drain<void>();
    final streamDone = Completer<void>();
    final stream = process.stdout
        .map((chunk) {
          bytes += chunk.length;
          if (bytes > 256 * 1024) {
            throw const FormatException('Resposta musical excedeu o limite.');
          }
          return chunk;
        })
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          try {
            if (line.length > 32768) {
              throw const FormatException('Resposta musical inválida.');
            }
            final event = jsonDecode(line) as Map<String, dynamic>;
            if (event['event'] == 'stage') {
              final message = event['message'];
              if (message is String && message.length <= 200) {
                onStage?.call(message);
              }
            } else if (event['event'] == 'progress') {
              onProgress?.call(TransferProgress.fromEvent(event));
            } else if (event['event'] == 'result' && !result.isCompleted) {
              result
                  .complete(Map<String, dynamic>.from(event['result'] as Map));
            } else if (event['event'] == 'error' && !result.isCompleted) {
              final message = event['message'];
              result.completeError(FormatException(
                  message is String && message.length <= 300
                      ? message
                      : 'A fonte musical não concluiu a operação.'));
            }
          } catch (error) {
            if (!result.isCompleted) result.completeError(error);
            unawaited(stop());
          }
        }, onError: (Object error) {
          if (!result.isCompleted) result.completeError(error);
          unawaited(stop());
        }, onDone: () {
          if (!streamDone.isCompleted) streamDone.complete();
        });
    // Attach an error handler before any child response/cancellation can arrive.
    final pending = result.future;
    unawaited(pending.then<void>((_) {}, onError: (Object _) {}));
    try {
      process.stdin.writeln(payload);
      await process.stdin.flush();
      if (!controlsOpen) await process.stdin.close();
      final code = await process.exitCode;
      await streamDone.future.timeout(const Duration(seconds: 10));
      await errors.timeout(const Duration(seconds: 10));
      cancellation?.check();
      if (!result.isCompleted) {
        throw FormatException(timedOut
            ? 'A fonte demorou demais. Tente novamente.'
            : 'O motor musical não concluiu a operação '
                '(saída $code; $bytes bytes de resposta).');
      }
      final value = await pending;
      if (code != 0) {
        throw const FormatException('O motor musical encerrou com falha.');
      }
      return value;
    } finally {
      // The next request finds a spare ready again.
      warm();
      timer.cancel();
      controlsOpen = false;
      if (engineTransfer(request['operation'])) {
        try {
          await process.stdin.close();
        } catch (_) {/* Owned worker exited. */}
      }
      await stream.cancel();
      if (!result.isCompleted) {
        result.completeError(
            const FormatException('Operação musical interrompida.'));
      }
      if (terminating) await process.exitCode;
    }
  }
}

/// Operations that transfer a file accept pause controls and run longer.
bool engineTransfer(Object? operation) =>
    operation == 'download' || operation == 'mediaDownload';

Duration engineTimeLimit(Object? operation) => switch (operation) {
      'download' => const Duration(minutes: 6),
      // Videos may reach 2 GB; the time paused does not count.
      'mediaDownload' => const Duration(minutes: 60),
      'mediaAnalyze' => const Duration(seconds: 90),
      // FFmpeg re-encodes the received Deezer track; slower on a phone.
      'finishAudio' => const Duration(minutes: 3),
      // YouTube's signature check runs in QuickJS on Android, slower than on
      // Windows; "Ouvir" waits up to 3 minutes before giving up.
      'streamUrl' => const Duration(minutes: 3),
      // On Android the first check after an update includes unpacking the
      // runtime; it runs in the background, so it may take its time.
      'health' => const Duration(minutes: 10),
      _ => const Duration(seconds: 65),
    };
