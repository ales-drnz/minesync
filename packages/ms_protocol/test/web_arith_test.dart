// Arithmetic that must give the same result on the VM and in the web build
// compiled to JavaScript (where bit shifts are 32-bit). It also runs with
// `dart test -p node` (tools/check.sh).
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('free space threshold in GiB beyond 4 GiB', () {
    const total = 2 * 1024 * gibBytes; // 2 TiB
    expect(
      const DiskSettings(minFreeGiB: 10, minFreePercent: 0).thresholdFor(total),
      10 * gibBytes,
    );
    expect(const DiskSettings(minFreeGiB: 5, minFreePercent: 1).thresholdFor(total), total ~/ 100);
    expect(gibBytes, 1073741824);
  });
}
