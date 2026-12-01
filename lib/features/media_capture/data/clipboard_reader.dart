import 'dart:io';
import 'package:flutter/services.dart';

/// Reads the system clipboard for the link capture.
class ClipboardReader {
  const ClipboardReader();
  static const _android = MethodChannel('br.com.definitivedownloader/files');

  /// Changes with every new copy; null when the system does not tell, and
  /// then the text is compared instead. On Android this avoids reading the
  /// clip (and the system notice) when nothing new was copied.
  Future<int?> stamp() async {
    if (!Platform.isAndroid) return null;
    try {
      return await _android.invokeMethod<int>('clipboardStamp');
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<String?> text() async =>
      (await Clipboard.getData(Clipboard.kTextPlain))?.text;
}
