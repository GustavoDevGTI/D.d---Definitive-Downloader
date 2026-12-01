import 'dart:io';
import 'package:flutter/services.dart';

/// Notice of a link received by Capturar links. On Windows it is a system
/// notification in the corner of the screen (the next one replaces it) with
/// the app's own chime. On Android the chime plays and the app shows the
/// notice itself, since links are read only while the app is open.
class LinkNotice {
  const LinkNotice();
  static const _windows = MethodChannel('br.com.definitivedownloader/notice');
  static const _android = MethodChannel('br.com.definitivedownloader/files');

  /// True when the system showed the notice; otherwise the app shows it.
  Future<bool> received(String title, String body) async {
    try {
      if (Platform.isWindows) {
        return await _windows.invokeMethod<bool>('linkReceived',
                {'title': title, 'body': body, 'sound': true}) ??
            false;
      }
      if (Platform.isAndroid) {
        await _android.invokeMethod<void>('playLinkNotice');
      }
    } catch (_) {
      // A notice never interrupts the capture: the app shows its own.
    }
    return false;
  }
}
