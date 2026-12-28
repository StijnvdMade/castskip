import 'dart:convert';
import 'dart:typed_data';

/// The Cast V2 CastMessage protobuf subset used by the receiver and MDX.
/// Each envelope starts with a network-order uint32, independent of TLS records.
class CastMessage {
  const CastMessage(
    this.source,
    this.destination,
    this.namespace,
    this.payload,
  );
  final String source, destination, namespace;
  final Map<String, dynamic> payload;

  Uint8List encode() {
    final body = BytesBuilder()..add([8, 0]); // CASTV2_1_0
    void field(int tag, String text) {
      final bytes = utf8.encode(text);
      body.addByte((tag << 3) | 2);
      var size = bytes.length;
      while (size >= 128) {
        body.addByte(128 | (size & 127));
        size >>= 7;
      }
      body
        ..addByte(size)
        ..add(bytes);
    }

    field(2, source);
    field(3, destination);
    field(4, namespace);
    body.add([40, 0]); // STRING
    field(6, jsonEncode(payload));
    final result = Uint8List(4 + body.length);
    ByteData.sublistView(result).setUint32(0, body.length);
    result.setAll(4, body.takeBytes());
    return result;
  }

  static CastMessage? decode(Uint8List bytes) {
    var offset = 0;
    Never invalid() => throw const FormatException('Cast-frame');
    int readVarint() {
      var value = 0;
      for (var shift = 0; shift < 63 && offset < bytes.length; shift += 7) {
        final next = bytes[offset++];
        value |= (next & 127) << shift;
        if (next < 128) return value;
      }
      invalid();
    }

    final fields = <int, String>{};
    while (offset < bytes.length) {
      final key = readVarint();
      final tag = key >> 3;
      switch (key & 7) {
        case 0:
          final value = readVarint();
          if ((tag == 1 || tag == 5) && value != 0) return null;
        case 2:
          final length = readVarint();
          final end = offset + length;
          if (end > bytes.length) invalid();
          if (tag == 2 || tag == 3 || tag == 4 || tag == 6) {
            fields[tag] = utf8.decode(
              Uint8List.sublistView(bytes, offset, end),
            );
          }
          offset = end;
        case 1:
          offset += 8;
        case 5:
          offset += 4;
        default:
          invalid();
      }
    }
    if (offset != bytes.length || fields.length != 4) invalid();
    final json = jsonDecode(fields[6]!);
    if (json is! Map<String, dynamic>) invalid();
    return CastMessage(fields[2]!, fields[3]!, fields[4]!, json);
  }

  static Stream<CastMessage> frames(Stream<Uint8List> source) async* {
    final header = Uint8List(4);
    var target = header;
    var filled = 0;
    await for (final chunk in source) {
      var cursor = 0;
      while (cursor < chunk.length) {
        final count = (chunk.length - cursor).clamp(0, target.length - filled);
        target.setRange(filled, filled + count, chunk, cursor);
        filled += count;
        cursor += count;
        if (filled != target.length) continue;
        filled = 0;
        if (identical(target, header)) {
          final size = ByteData.sublistView(header).getUint32(0);
          if (size == 0 || size > 1024 * 1024) {
            throw const FormatException('Cast-lengte');
          }
          target = Uint8List(size);
        } else {
          final message = decode(target);
          target = header;
          if (message != null) yield message;
        }
      }
    }
    if (filled != 0 || !identical(target, header)) {
      throw const FormatException('Cast onvolledig');
    }
  }
}
