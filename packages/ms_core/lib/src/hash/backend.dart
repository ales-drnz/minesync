// Common interface of the SHA-256 backends and backend selection.
//
// Order: the platform's native backend (CNG / CommonCrypto / OpenSSL), then
// package:crypto in pure Dart. MINESYNC_HASH_BACKEND=crypto forces the
// fallback (tests and diagnosis).
import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'native_linux.dart' as linux;
import 'native_macos.dart' as macos;
import 'native_windows.dart' as windows;
import 'pure.dart';

/// Incremental SHA-256 context. Reusable: after [finish] it starts over, so
/// workers do not reallocate a context for every file.
abstract class Sha256Ctx {
  /// Adds [data] (optionally only [start]..[end]).
  void update(Uint8List data, [int start = 0, int? end]);

  /// 1 MiB staging area: whoever reads from a file reads into it and then
  /// calls [updateBuffer], so the bytes go from the kernel to the hash with
  /// no other copy (for native backends it is native memory).
  Uint8List get buffer;

  /// Adds the first [n] bytes of [buffer].
  void updateBuffer(int n);

  /// Adds [n] bytes of the staging area of [src] starting from [start]: it
  /// serves to compute the hash of the file and that of its chunks together,
  /// reading only once.
  void updateFrom(Sha256Ctx src, int start, int n);

  /// Closes the current digest (32 bytes) and reinitialises the context.
  Uint8List finish();

  /// Frees native resources. After dispose the context is not usable.
  void dispose();
}

abstract class Sha256Backend {
  /// Short name: "openssl", "commoncrypto", "cng" or "crypto".
  String get name;

  /// Detail for the log (library loaded, reason for the fallback, ...).
  String get detail;

  bool get isNative;

  Sha256Ctx newCtx();
}

/// Backend chosen for this isolate (every isolate reloads the library:
/// DynamicLibrary.open is cheap and the result is identical).
final Sha256Backend backend = _select(Platform.environment['MINESYNC_HASH_BACKEND']);

/// Backend by name, for comparisons in tests. null if unavailable.
Sha256Backend? backendByName(String name) => switch (name) {
  'native' => _tryNative().$1,
  'crypto' => CryptoBackend(''),
  _ => null,
};

(Sha256Backend?, String) _tryNative() {
  try {
    if (Platform.isLinux || Platform.isAndroid) return (linux.OpenSslBackend.load(), '');
    if (Platform.isMacOS || Platform.isIOS) return (macos.CommonCryptoBackend.load(), '');
    if (Platform.isWindows) return (windows.CngBackend.load(), '');
    return (null, 'platform not supported');
  } catch (e) {
    return (null, '$e');
  }
}

Sha256Backend _select(String? forced) {
  if (forced == 'crypto') return CryptoBackend('forced by MINESYNC_HASH_BACKEND');
  final (native, why) = _tryNative();
  if (native != null) return native;
  return CryptoBackend('native not available: $why');
}

/// Size of the staging area.
const stageSize = 1 << 20;

/// Base of the FFI backends. `.address` of Uint8Lists works only with static
/// @Native functions, not with ones looked up in a library loaded at
/// runtime: that is why the data goes through a native buffer.
abstract class NativeCtx implements Sha256Ctx {
  NativeCtx() : this._(malloc<Uint8>(stageSize + 64));
  // The native block frees itself when its outer view is collected by the
  // GC. [buffer] is a sublistView of that view and keeps it alive (an
  // unread "owner" field would be eliminated by the AOT: tried,
  // segfault).
  NativeCtx._(this._stage)
    : buffer = Uint8List.sublistView(
        _stage.asTypedList(stageSize + 64, finalizer: malloc.nativeFree),
        0,
        stageSize,
      );
  final Pointer<Uint8> _stage;
  @override
  final Uint8List buffer;

  /// 64 native bytes after the staging area, for digest and output lengths.
  Pointer<Uint8> get scratch => _stage + stageSize;

  /// Copy of the digest from the scratch.
  Uint8List takeDigest() => Uint8List.fromList(scratch.asTypedList(32));

  /// Adds [n] bytes from native memory.
  void updatePtr(Pointer<Uint8> p, int n);

  @override
  void updateBuffer(int n) {
    if (n > 0) updatePtr(_stage, n);
  }

  @override
  void updateFrom(Sha256Ctx src, int start, int n) {
    if (n <= 0) return;
    if (src is NativeCtx) {
      updatePtr(src._stage + start, n);
    } else {
      update(src.buffer, start, start + n);
    }
  }

  /// Dart-heap data: block copy into the native area (memcpy, ~10x faster
  /// than the hash itself).
  @override
  void update(Uint8List data, [int start = 0, int? end]) {
    final e = end ?? data.length;
    final b = buffer;
    for (var s = start; s < e; s += stageSize) {
      final n = (e - s) < stageSize ? e - s : stageSize;
      b.setRange(0, n, data, s);
      updatePtr(_stage, n);
    }
  }
}
