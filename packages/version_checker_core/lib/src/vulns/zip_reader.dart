import 'dart:io';
import 'dart:typed_data';

/// zip の中の 1 ファイル。
class ZipEntry {
  const ZipEntry(
    this.name,
    this.localHeaderOffset,
    this.compressedSize,
    this.method,
  );
  final String name;
  final int localHeaderOffset;
  final int compressedSize;

  /// 0 = 無圧縮、8 = deflate。
  final int method;
}

/// zip を全部メモリに載せずに読む（中央ディレクトリだけ読み、各ファイルは必要なときに読む）。
/// Zip64（4 GB 超・65535 件超）にも対応する。暗号化や分割された zip には対応しない。
class ZipReader {
  ZipReader._(this._file, this.entries);

  final RandomAccessFile _file;
  final List<ZipEntry> entries;

  static Future<ZipReader> open(String path) async {
    final f = await File(path).open();
    try {
      return ZipReader._(f, await _readCentralDirectory(f));
    } catch (_) {
      await f.close();
      rethrow;
    }
  }

  Future<void> close() => _file.close();

  /// 1 ファイルを展開したバイト列。
  Future<List<int>> read(ZipEntry e) =>
      readAt(e.localHeaderOffset, e.compressedSize, e.method);

  /// 位置を指定して読む（索引に保存した位置から読むため）。
  Future<List<int>> readAt(
    int localHeaderOffset,
    int compressedSize,
    int method,
  ) async {
    await _file.setPosition(localHeaderOffset);
    final header = ByteData.sublistView(await _readExactly(30));
    if (header.getUint32(0, Endian.little) != 0x04034b50) {
      throw const FormatException('corrupt zip local header');
    }
    final nameLen = header.getUint16(26, Endian.little);
    final extraLen = header.getUint16(28, Endian.little);
    await _file.setPosition(localHeaderOffset + 30 + nameLen + extraLen);
    final data = await _readExactly(compressedSize);
    return switch (method) {
      0 => data,
      8 => ZLibDecoder(raw: true).convert(data),
      _ => throw FormatException('unsupported zip compression method: $method'),
    };
  }

  Future<Uint8List> _readExactly(int n) async {
    final b = await _file.read(n);
    if (b.length != n) throw const FormatException('zip ends unexpectedly');
    return b;
  }

  static Future<List<ZipEntry>> _readCentralDirectory(
    RandomAccessFile f,
  ) async {
    final length = await f.length();
    // 終わりのレコード（EOCD）は最後の 22 + 最大 65535 バイト（コメント）の中にある。
    final tailLen = length < 66000 ? length : 66000;
    await f.setPosition(length - tailLen);
    final tail = ByteData.sublistView(await f.read(tailLen));
    var eocd = -1;
    for (var i = tailLen - 22; i >= 0; i--) {
      if (tail.getUint32(i, Endian.little) == 0x06054b50) {
        eocd = i;
        break;
      }
    }
    if (eocd < 0) throw const FormatException('not a zip file');
    var count = tail.getUint16(eocd + 10, Endian.little);
    var cdSize = tail.getUint32(eocd + 12, Endian.little);
    var cdOffset = tail.getUint32(eocd + 16, Endian.little);

    if (count == 0xFFFF || cdSize == 0xFFFFFFFF || cdOffset == 0xFFFFFFFF) {
      // Zip64: EOCD の 20 バイト前に locator がある。
      final loc = eocd - 20;
      if (loc < 0 || tail.getUint32(loc, Endian.little) != 0x07064b50) {
        throw const FormatException('Zip64 locator not found');
      }
      final recOffset = tail.getUint64(loc + 8, Endian.little);
      await f.setPosition(recOffset);
      final rec = ByteData.sublistView(await f.read(56));
      if (rec.getUint32(0, Endian.little) != 0x06064b50) {
        throw const FormatException('corrupt Zip64 end record');
      }
      count = rec.getUint64(32, Endian.little);
      cdSize = rec.getUint64(40, Endian.little);
      cdOffset = rec.getUint64(48, Endian.little);
    }

    await f.setPosition(cdOffset);
    final cd = ByteData.sublistView(await f.read(cdSize));
    final entries = <ZipEntry>[];
    var p = 0;
    for (var n = 0; n < count; n++) {
      if (cd.getUint32(p, Endian.little) != 0x02014b50) {
        throw const FormatException('corrupt zip central directory');
      }
      final method = cd.getUint16(p + 10, Endian.little);
      var comp = cd.getUint32(p + 20, Endian.little);
      final uncomp = cd.getUint32(p + 24, Endian.little);
      final nameLen = cd.getUint16(p + 28, Endian.little);
      final extraLen = cd.getUint16(p + 30, Endian.little);
      final commentLen = cd.getUint16(p + 32, Endian.little);
      var offset = cd.getUint32(p + 42, Endian.little);
      final name = String.fromCharCodes(
        Uint8List.sublistView(cd, p + 46, p + 46 + nameLen),
      );
      // Zip64 の拡張フィールド（ID 0x0001）に本当の大きさ・位置がある。
      var e = p + 46 + nameLen;
      final extraEnd = e + extraLen;
      while (e + 4 <= extraEnd) {
        final id = cd.getUint16(e, Endian.little);
        final size = cd.getUint16(e + 2, Endian.little);
        if (id == 0x0001) {
          var q = e + 4;
          if (uncomp == 0xFFFFFFFF) q += 8;
          if (comp == 0xFFFFFFFF) {
            comp = cd.getUint64(q, Endian.little);
            q += 8;
          }
          if (offset == 0xFFFFFFFF) offset = cd.getUint64(q, Endian.little);
        }
        e += 4 + size;
      }
      entries.add(ZipEntry(name, offset, comp, method));
      p = extraEnd + commentLen;
    }
    return entries;
  }
}
