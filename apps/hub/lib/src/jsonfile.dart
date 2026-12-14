// Reading and writing the hub's JSON documents. Every write goes through
// writeAtomic of ms_core (temp file, fsync, rename, fsync of the folder).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:ms_core/ms_core.dart';

import 'disk.dart';

/// Reads and decodes [path]. Throws [FileSystemException] if it is missing
/// and [FormatException] if the content is not valid JSON.
Future<Object?> readJsonFile(String path) async {
  final bytes = await File(path).readAsBytes();
  return jsonDecode(utf8.decode(bytes));
}

/// Like [readJsonFile] but null if the file does not exist or is unreadable.
Future<Object?> tryReadJsonFile(String path) async {
  try {
    return await readJsonFile(path);
  } on FileSystemException {
    return null;
  } on FormatException {
    return null;
  }
}

/// Writes [value] as JSON to [path], atomically and durably. With [mode]
/// (e.g. 0x180 = 0600) the temp file gets those permissions before the
/// rename, so the file is never readable by others.
Future<void> writeJsonAtomic(String path, Object? value, {int? mode}) async {
  final bytes = utf8.encode(jsonEncode(value));
  if (mode == null) return writeAtomic(path, bytes);
  final tmp = await writeTemp(path, Uint8List.fromList(bytes));
  try {
    chmodSync(tmp, mode);
  } catch (_) {
    await File(tmp).delete();
    rethrow;
  }
  await commitTemp(tmp, path);
}

/// Deletes the writeAtomic temp files left in [dir] by a crash.
Future<int> sweepPartFiles(String dir) async {
  var n = 0;
  final d = Directory(dir);
  if (!await d.exists()) return 0;
  await for (final e in d.list()) {
    if (e is File && e.path.endsWith(partSuffix)) {
      try {
        await e.delete();
        n++;
      } on FileSystemException {
        // already gone
      }
    }
  }
  return n;
}
