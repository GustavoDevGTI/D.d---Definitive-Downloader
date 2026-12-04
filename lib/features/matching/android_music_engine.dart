import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import '../downloads/download_cancellation.dart';
import '../downloads/transfer_progress.dart';
import 'music_engine.dart';

class _AndroidOperation {
  _AndroidOperation(this.stage, this.progress);
  final void Function(String)? stage;
  final void Function(TransferProgress)? progress;
  FormatException? error;
}

/// Android ABI runtime and owned process groups behind the existing protocol.
class AndroidMusicEngine implements MusicEngine {
  AndroidMusicEngine._() {
    channel.setMethodCallHandler((call) async {
      if (call.method != 'event') return;
      if (call.arguments is! Map) return;
      final args = Map<Object?, Object?>.from(call.arguments as Map);
      final operation = _operations[args['id']];
      if (operation == null) return;
      try {
        final line = args['line'];
        if (line is! String || line.length > 32768) {
          throw const FormatException();
        }
        final event = Map<String, dynamic>.from(jsonDecode(line) as Map);
        if (event['event'] == 'stage') {
          final message = event['message'];
          if (message is String && message.length <= 200) {
            operation.stage?.call(message);
          }
        } else if (event['event'] == 'progress') {
          final measurement = TransferProgress.fromEvent(event);
          operation.progress?.call(measurement);
        }
      } catch (_) {
        operation.error =
            const FormatException('Resposta musical Android inválida.');
        unawaited(channel.invokeMethod<void>('control',
            {'id': args['id'], 'control': 'cancel'}).catchError((Object _) {}));
      }
    });
  }
  static const channel = MethodChannel('br.com.definitivedownloader/music');
  final _operations = <String, _AndroidOperation>{};
  var _serial = 0;
  bool _available = false;
  bool _checking = true;
  String initializationError = '';

  /// Completes when the capability check ends, whatever its result.
  late final Future<void> ready;

  /// Optimistic while the check runs: operations asked meanwhile wait for it
  /// in [call] instead of failing, and become unavailable if it fails.
  @override
  bool get available => _checking || _available;

  /// Starts the engine without waiting for it. After an update the native
  /// side unpacks the runtime first, which takes minutes on slower phones;
  /// the app must not stay on the launch screen meanwhile.
  static AndroidMusicEngine start() {
    final engine = AndroidMusicEngine._();
    engine.ready = engine._checkHealth();
    return engine;
  }

  /// Starts the engine and waits for the capability check.
  static Future<AndroidMusicEngine> installed() async {
    final engine = start();
    await engine.ready;
    return engine;
  }

  Future<void> _checkHealth() async {
    try {
      final response = await _call({'operation': 'health'});
      _available = response['ready'] == true &&
          response['protocol'] == 1 &&
          response['platform'] == 'android' &&
          response['codecValidated'] == true &&
          response['blockVectorValidated'] == true;
      if (!_available) {
        initializationError =
            'O motor musical Android não passou na validação de capacidade.';
      }
    } catch (_) {
      initializationError = 'Não foi possível iniciar o motor musical Android.';
    } finally {
      _checking = false;
    }
  }

  @override
  Future<Map<String, dynamic>> call(Map<String, dynamic> request,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress}) async {
    if (_checking) {
      onStage?.call('Preparando o motor musical');
      await ready;
      cancellation?.check();
    }
    if (!_available) {
      throw FormatException(initializationError.isEmpty
          ? 'O motor musical Android não está disponível.'
          : initializationError);
    }
    return _call(request,
        cancellation: cancellation, onStage: onStage, onProgress: onProgress);
  }

  Future<Map<String, dynamic>> _call(Map<String, dynamic> request,
      {DownloadCancellation? cancellation,
      void Function(String)? onStage,
      void Function(TransferProgress)? onProgress}) async {
    final payload = jsonEncode(request);
    if (utf8.encode(payload).length > 32768) {
      throw const FormatException('Requisição musical excedeu o limite.');
    }
    cancellation?.check();
    final id = '${DateTime.now().microsecondsSinceEpoch}-${_serial++}';
    final operation = _AndroidOperation(onStage, onProgress);
    _operations[id] = operation;
    var previousPause = false, stopping = false, timedOut = false;
    final watch = Stopwatch()..start();
    var last = Duration.zero, elapsed = Duration.zero;
    Future<void> control(String name, [bool? enabled]) async {
      try {
        await channel.invokeMethod<void>('control', {
          'id': id,
          'control': name,
          if (enabled != null) 'enabled': enabled
        });
      } on PlatformException {/* Native operation may already have exited. */}
    }

    final timer = Timer.periodic(const Duration(milliseconds: 200), (_) {
      final now = watch.elapsed;
      if (cancellation?.pauseMode != true) elapsed += now - last;
      last = now;
      final limit = engineTimeLimit(request['operation']);
      if (!stopping && (cancellation?.cancelled == true || elapsed > limit)) {
        stopping = true;
        timedOut = elapsed > limit;
        unawaited(control('cancel'));
      }
      final paused = cancellation?.pauseMode == true;
      if (!stopping &&
          engineTransfer(request['operation']) &&
          paused != previousPause) {
        previousPause = paused;
        unawaited(control('pause', paused));
      }
    });
    try {
      final raw = await channel
          .invokeMethod<String>('run', {'id': id, 'request': payload});
      cancellation?.check();
      if (operation.error != null) throw operation.error!;
      if (timedOut) {
        throw const FormatException('A fonte demorou demais. Tente novamente.');
      }
      if (raw == null || utf8.encode(raw).length > 32768) {
        throw const FormatException('Resposta musical inválida.');
      }
      return Map<String, dynamic>.from(jsonDecode(raw) as Map);
    } on PlatformException catch (error) {
      cancellation?.check();
      if (operation.error != null) throw operation.error!;
      throw FormatException(timedOut
          ? 'A fonte demorou demais. Tente novamente.'
          : error.message?.isNotEmpty == true && error.message!.length <= 300
              ? error.message!
              : 'A fonte musical não concluiu a operação.');
    } finally {
      timer.cancel();
      _operations.remove(id);
    }
  }
}
