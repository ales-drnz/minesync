part of '../server.dart';

/// Blob download and upload.
extension HubBlobs on Hub {
  Future<void> _getBlob(HttpRequest req, String h) async {
    final res = req.response;
    final blobs = store.blobs;
    final range = req.headers.value(HttpHeaders.rangeHeader);
    final zstdStored = blobs.isZstd(h);
    res.headers
      ..set(HttpHeaders.acceptRangesHeader, 'bytes')
      ..set(HttpHeaders.varyHeader, 'Accept-Encoding')
      ..contentType = ContentType.binary;
    // a zstd blob goes out as it is stored to whoever accepts it: no work
    if (zstdStored && range == null && _accepts(req, BlobCoding.zstd.header)) {
      final f = File(blobs.zstPathOf(h));
      final int zlen;
      try {
        zlen = await f.length();
      } on FileSystemException {
        throw ApiError(ErrorCode.notFound, 'blob $h: not found');
      }
      res
        ..headers.set(HttpHeaders.contentEncodingHeader, BlobCoding.zstd.header)
        ..contentLength = zlen;
      if (req.method == 'HEAD') return res.close();
      await res.addStream(f.openRead());
      return res.close();
    }
    // otherwise the decoded bytes: from the raw file, or the zstd blob
    // decoded whole (at most one chunk)
    final f = File(blobs.pathOf(h));
    Uint8List? decoded;
    final int len;
    try {
      if (zstdStored) {
        decoded = await blobs.readRaw(h);
        len = decoded.length;
      } else {
        len = await f.length();
      }
    } on FileSystemException {
      throw ApiError(ErrorCode.notFound, 'blob $h: not found');
    }
    var start = 0, end = len - 1; // inclusive bounds
    if (range != null) {
      final m = RegExp(r'^bytes=(\d*)-(\d*)$').firstMatch(range.trim());
      var ok = m != null && (m[1]!.isNotEmpty || m[2]!.isNotEmpty);
      if (ok) {
        if (m[1]!.isEmpty) {
          start = max(0, len - int.parse(m[2]!)); // suffix: last n bytes
        } else {
          start = int.parse(m[1]!);
          if (m[2]!.isNotEmpty) end = min(int.parse(m[2]!), len - 1);
        }
        ok = start < len && start <= end;
      }
      if (!ok) {
        res
          ..statusCode = HttpStatus.requestedRangeNotSatisfiable
          ..headers.set(HttpHeaders.contentRangeHeader, 'bytes */$len');
        return res.close();
      }
      res
        ..statusCode = HttpStatus.partialContent
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $start-$end/$len');
    }
    // a blob stored raw (before 0.1.8) is compressed on the way out while a
    // slot is free: zstd for clients from 0.1.8, gzip for older ones
    final coding = _accepts(req, BlobCoding.zstd.header)
        ? BlobCoding.zstd
        : _accepts(req, 'gzip')
        ? BlobCoding.gzip
        : null;
    if (req.method == 'GET' &&
        range == null &&
        coding != null &&
        len >= gzipMinBlob &&
        len <= gzipMaxBlob &&
        _gzipping < Hub._gzipSlots) {
      _gzipping++;
      final Uint8List raw;
      final Uint8List? z;
      try {
        raw = decoded ?? await f.readAsBytes();
        z = await compressIfWorth(raw, coding);
      } finally {
        _gzipping--;
      }
      if (z != null) res.headers.set(HttpHeaders.contentEncodingHeader, coding.header);
      final body = z ?? raw;
      res.contentLength = body.length;
      res.add(body);
      return res.close();
    }
    res.contentLength = end - start + 1;
    if (req.method == 'HEAD' || len == 0) return res.close();
    if (decoded != null) {
      res.add(Uint8List.sublistView(decoded, start, end + 1));
      return res.close();
    }
    // openRead reads in 64 KiB blocks and addStream respects the socket's
    // backpressure: memory does not grow with the blob
    await res.addStream(f.openRead(start, end + 1));
    await res.close();
  }
}
