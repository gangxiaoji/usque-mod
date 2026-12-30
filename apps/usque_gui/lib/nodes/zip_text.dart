/// Minimal read-only ZIP extractor for text entries (stored +
/// deflate), so `.zip` node/config imports work without a new
/// dependency. Returns entry name -> decoded text for entries that
/// look like text; binary/unreadable entries are skipped.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

Map<String, String> unzipTextEntries(List<int> bytes) {
  final data = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
  final view = ByteData.sublistView(data);
  // Find End Of Central Directory (scan the tail for its signature).
  var eocd = -1;
  final floor = data.length > 65557 ? data.length - 65557 : 0;
  for (var i = data.length - 22; i >= floor; i--) {
    if (view.getUint32(i, Endian.little) == 0x06054b50) {
      eocd = i;
      break;
    }
  }
  if (eocd < 0) return const {};
  final count = view.getUint16(eocd + 10, Endian.little);
  var offset = view.getUint32(eocd + 16, Endian.little);
  final out = <String, String>{};
  for (var n = 0; n < count; n++) {
    if (offset + 46 > data.length ||
        view.getUint32(offset, Endian.little) != 0x02014b50) {
      break;
    }
    final method = view.getUint16(offset + 10, Endian.little);
    final compressedSize = view.getUint32(offset + 20, Endian.little);
    final nameLen = view.getUint16(offset + 28, Endian.little);
    final extraLen = view.getUint16(offset + 30, Endian.little);
    final commentLen = view.getUint16(offset + 32, Endian.little);
    final localOffset = view.getUint32(offset + 42, Endian.little);
    final name = utf8.decode(
      data.sublist(offset + 46, offset + 46 + nameLen),
      allowMalformed: true,
    );
    offset += 46 + nameLen + extraLen + commentLen;
    if (name.endsWith('/') || compressedSize == 0) continue;
    // Local header: variable name/extra lengths precede the payload.
    if (localOffset + 30 > data.length ||
        view.getUint32(localOffset, Endian.little) != 0x04034b50) {
      continue;
    }
    final localNameLen = view.getUint16(localOffset + 26, Endian.little);
    final localExtraLen = view.getUint16(localOffset + 28, Endian.little);
    final start = localOffset + 30 + localNameLen + localExtraLen;
    if (start + compressedSize > data.length) continue;
    final payload = data.sublist(start, start + compressedSize);
    try {
      final raw = switch (method) {
        0 => payload,
        8 => ZLibDecoder(raw: true).convert(payload),
        _ => null,
      };
      if (raw == null) continue;
      out[name] = utf8.decode(raw);
    } catch (_) {
      // Not text / corrupt entry: skip it, keep the rest.
    }
  }
  return out;
}
