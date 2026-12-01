import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Android: links sent to Capturar mídias from other apps, by the
/// "Capturar mídias (D.d)" share target or the "Capturar link copiado"
/// button of the link capture notification. They wait natively until taken.
class SharedMediaLinks extends ChangeNotifier {
  SharedMediaLinks() {
    if (Platform.isAndroid) {
      _channel.setMethodCallHandler((call) async {
        if (call.method == 'changed') notifyListeners();
      });
    }
  }

  /// Only Android receives links from other apps this way.
  static SharedMediaLinks? forPlatform() =>
      Platform.isAndroid ? SharedMediaLinks() : null;

  static const _channel =
      MethodChannel('br.com.definitivedownloader/media-links');

  /// Texts received since the last call, in order; each may hold many links.
  Future<List<String>> take() async {
    if (!Platform.isAndroid) return const [];
    try {
      return List<String>.from(
          await _channel.invokeListMethod<String>('take') ?? const []);
    } catch (_) {
      return const [];
    }
  }

  /// Shows or hides the notification with the "Capturar link copiado"
  /// button. False when Android did not allow notifications.
  Future<bool> notification(bool enabled) async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>(
              'captureNotification', {'enabled': enabled}) ??
          false;
    } catch (_) {
      return false;
    }
  }

  /// Whether the notification is on screen (native tests).
  Future<bool> notificationShown() async {
    if (!Platform.isAndroid) return false;
    try {
      return await _channel.invokeMethod<bool>('notificationShown') ?? false;
    } catch (_) {
      return false;
    }
  }

  @override
  void dispose() {
    if (Platform.isAndroid) _channel.setMethodCallHandler(null);
    super.dispose();
  }
}
