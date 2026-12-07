import 'dart:convert';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'blowfish_tables.dart';

/// Blowfish, decryption only, for the provider's legacy recording blocks.
/// Account credentials never pass through here; they stay in the OS vault.
class Blowfish {
  Blowfish(List<int> key) {
    if (key.isEmpty || key.length > 56) {
      throw const FormatException('Chave de bloco inválida.');
    }
    _p.setAll(0, blowfishP);
    for (var box = 0; box < 4; box++) {
      _s.setAll(box * 256, blowfishS[box]);
    }
    var j = 0;
    for (var i = 0; i < 18; i++) {
      var data = 0;
      for (var k = 0; k < 4; k++) {
        data = ((data << 8) | key[j]) & _mask;
        j = (j + 1) % key.length;
      }
      _p[i] ^= data;
    }
    var l = 0, r = 0;
    for (var i = 0; i < 18; i += 2) {
      (l, r) = _encrypt(l, r);
      _p[i] = l;
      _p[i + 1] = r;
    }
    for (var i = 0; i < 1024; i += 2) {
      (l, r) = _encrypt(l, r);
      _s[i] = l;
      _s[i + 1] = r;
    }
  }

  static const _mask = 0xffffffff;
  final _p = Uint32List(18);
  final _s = Uint32List(1024);

  int _f(int x) =>
      ((((_s[x >> 24] + _s[256 + ((x >> 16) & 0xff)]) & _mask) ^
              _s[512 + ((x >> 8) & 0xff)]) +
          _s[768 + (x & 0xff)]) &
      _mask;

  (int, int) _encrypt(int l, int r) {
    for (var i = 0; i < 16; i += 2) {
      l ^= _p[i];
      r ^= _f(l);
      r ^= _p[i + 1];
      l ^= _f(r);
    }
    return (r ^ _p[17], l ^ _p[16]);
  }

  (int, int) _decrypt(int l, int r) {
    for (var i = 17; i > 1; i -= 2) {
      l ^= _p[i];
      r ^= _f(l);
      r ^= _p[i - 1];
      l ^= _f(r);
    }
    return (r ^ _p[0], l ^ _p[1]);
  }

  /// CBC encryption of whole 8-byte blocks (fixtures for the decoder).
  Uint8List encryptCbc(List<int> data, List<int> iv) {
    if (data.length % 8 != 0 || iv.length != 8) {
      throw const FormatException('Bloco inválido.');
    }
    final input = ByteData.sublistView(Uint8List.fromList(data));
    final output = ByteData(data.length);
    final vector = ByteData.sublistView(Uint8List.fromList(iv));
    var l = vector.getUint32(0), r = vector.getUint32(4);
    for (var offset = 0; offset < data.length; offset += 8) {
      (l, r) = _encrypt(
          l ^ input.getUint32(offset), r ^ input.getUint32(offset + 4));
      output.setUint32(offset, l);
      output.setUint32(offset + 4, r);
    }
    return output.buffer.asUint8List();
  }

  /// CBC decryption of whole 8-byte blocks.
  Uint8List decryptCbc(List<int> data, List<int> iv) {
    if (data.length % 8 != 0 || iv.length != 8) {
      throw const FormatException('Bloco cifrado inválido.');
    }
    final input = ByteData.sublistView(Uint8List.fromList(data));
    final output = ByteData(data.length);
    final vector = ByteData.sublistView(Uint8List.fromList(iv));
    var previousL = vector.getUint32(0), previousR = vector.getUint32(4);
    for (var offset = 0; offset < data.length; offset += 8) {
      final cl = input.getUint32(offset), cr = input.getUint32(offset + 4);
      final (l, r) = _decrypt(cl, cr);
      output.setUint32(offset, l ^ previousL);
      output.setUint32(offset + 4, r ^ previousR);
      previousL = cl;
      previousR = cr;
    }
    return output.buffer.asUint8List();
  }
}

/// The recording's key, derived from its track ID as the engine did.
Uint8List deezerRecordingKey(String trackId) {
  if (!RegExp(r'^[1-9][0-9]{0,18}$').hasMatch(trackId)) {
    throw const FormatException('Identificador Deezer inválido.');
  }
  final digest = ascii.encode(md5.convert(ascii.encode(trackId)).toString());
  final seed = ascii.encode('g4el58wc0zvf9na1');
  return Uint8List.fromList(
      [for (var i = 0; i < 16; i++) digest[i] ^ digest[i + 16] ^ seed[i]]);
}

/// Streaming decoder for the striped format: every third 2048-byte block is
/// encrypted; a final partial block is kept as it is. Independent of how the
/// network splits the chunks.
class DeezerBlocks {
  DeezerBlocks(String trackId)
      : _cipher = Blowfish(deezerRecordingKey(trackId));
  static const _iv = [0, 1, 2, 3, 4, 5, 6, 7];
  final Blowfish _cipher;
  final _pending = BytesBuilder(copy: true);
  var _index = 0;

  /// The decoded blocks completed by [chunk].
  List<Uint8List> add(List<int> chunk) {
    _pending.add(chunk);
    if (_pending.length < 2048) return const [];
    final bytes = _pending.takeBytes();
    final blocks = <Uint8List>[];
    var offset = 0;
    for (; offset + 2048 <= bytes.length; offset += 2048) {
      final block = Uint8List.sublistView(bytes, offset, offset + 2048);
      blocks.add(_index % 3 == 0
          ? _cipher.decryptCbc(block, _iv)
          : Uint8List.fromList(block));
      _index++;
    }
    if (offset < bytes.length) _pending.add(bytes.sublist(offset));
    return blocks;
  }

  /// The trailing partial block, unencrypted.
  Uint8List close() => _pending.takeBytes();
}
