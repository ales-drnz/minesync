import 'dart:io';

import 'package:ms_core/ms_core.dart';
import 'package:test/test.dart';

void main() {
  test('space of the temporary folder volume', () {
    final d = diskSpace(Directory.systemTemp.path);
    expect(d.total, greaterThan(1 << 30));
    expect(d.free, greaterThan(0));
    expect(d.free, lessThanOrEqualTo(d.total));
  });

  test('nonexistent path: error, no invented numbers', () {
    expect(
      () => diskSpace('${Directory.systemTemp.path}/non/esiste/xyz'),
      throwsA(isA<FileSystemException>()),
    );
  });
}
