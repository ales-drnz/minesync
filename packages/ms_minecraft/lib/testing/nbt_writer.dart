// For tests only: builds NBT documents (level.dat fixtures).
import 'dart:convert';
import 'dart:typed_data';

/// Builder of uncompressed NBT documents.
final class NbtWriter {
  final _b = BytesBuilder();

  Uint8List takeBytes() => _b.takeBytes();

  void _u16(int v) => _b.add([(v >> 8) & 0xff, v & 0xff]);
  void _i32(int v) => _b.add((ByteData(4)..setInt32(0, v)).buffer.asUint8List());
  void _i64(int v) => _b.add((ByteData(8)..setInt64(0, v)).buffer.asUint8List());

  void _name(int t, String name) {
    _b.addByte(t);
    final n = utf8.encode(name);
    _u16(n.length);
    _b.add(n);
  }

  /// Opens a compound (also the root, with an empty name).
  void begin(String name) => _name(10, name);
  void end() => _b.addByte(0);
  void byte(String name, int v) {
    _name(1, name);
    _b.addByte(v & 0xff);
  }

  void short(String name, int v) {
    _name(2, name);
    _u16(v & 0xffff);
  }

  void int32(String name, int v) {
    _name(3, name);
    _i32(v);
  }

  void int64(String name, int v) {
    _name(4, name);
    _i64(v);
  }

  void string(String name, String v) {
    _name(8, name);
    final n = utf8.encode(v);
    _u16(n.length);
    _b.add(n);
  }

  void intArray(String name, List<int> v) {
    _name(11, name);
    _i32(v.length);
    for (final x in v) {
      _i32(x);
    }
  }

  /// List of ints.
  void intList(String name, List<int> v) {
    _name(9, name);
    _b.addByte(3);
    _i32(v.length);
    for (final x in v) {
      _i32(x);
    }
  }

  /// Raw bytes (to build malformed input in tests).
  void raw(List<int> bytes) => _b.add(bytes);
}
