// Aritmetica che deve dare lo stesso risultato nella VM e nel web compilato
// in JavaScript (dove gli spostamenti di bit sono a 32 bit). Gira anche con
// `dart test -p node` (tools/check.sh).
import 'package:ms_protocol/ms_protocol.dart';
import 'package:test/test.dart';

void main() {
  test('soglia di spazio libero in GiB oltre i 4 GiB', () {
    const total = 2 * 1024 * gibBytes; // 2 TiB
    expect(
      const DiskSettings(minFreeGiB: 10, minFreePercent: 0).thresholdFor(total),
      10 * gibBytes,
    );
    expect(const DiskSettings(minFreeGiB: 5, minFreePercent: 1).thresholdFor(total), total ~/ 100);
    expect(gibBytes, 1073741824);
  });
}
