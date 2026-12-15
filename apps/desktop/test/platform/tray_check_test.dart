// The tray icon counts as available only if the system really shows it.
import 'package:flutter_test/flutter_test.dart';
import 'package:minesync_desktop/src/platform/tray_check.dart';

void main() {
  const fast = Duration(milliseconds: 1);

  Future<void> check(TrayProbes probes, {Duration areaWait = Duration.zero}) =>
      checkTray(probes, () async {}, areaWait: areaWait, placeWait: fast * 20, poll: fast);

  TrayProbes probes({bool? area = true, bool? loads = true, bool? Function()? placed}) =>
      TrayProbes(areaPresent: () => area, iconLoads: () => loads, iconPlaced: placed ?? () => true);

  test('everything there: available', () async {
    await check(probes());
  });

  test('unknown counts as there (no gdbus, other platforms)', () async {
    await check(probes(area: null, loads: null, placed: () => null));
  });

  test('no tray area: unavailable, closing will minimize', () async {
    await expectLater(check(probes(area: false)), throwsStateError);
  });

  test('icon file that does not load: unavailable', () async {
    await expectLater(check(probes(loads: false)), throwsStateError);
  });

  test('NIM_ADD failed: unavailable', () async {
    await expectLater(check(probes(placed: () => false)), throwsStateError);
  });

  test('taskbar arriving late at login: waits for it', () async {
    var calls = 0;
    await checkTray(
      TrayProbes(areaPresent: () => ++calls > 3, iconLoads: () => true, iconPlaced: () => true),
      () async {},
      areaWait: const Duration(seconds: 5),
      poll: fast,
    );
    expect(calls, 4);
  });

  test('icon placed a moment later: still available', () async {
    var calls = 0;
    await check(probes(placed: () => ++calls > 2));
  });

  test('the icon is placed only after the area and the file are fine', () async {
    var placed = false;
    await expectLater(
      checkTray(probes(loads: false), () async => placed = true, areaWait: Duration.zero),
      throwsStateError,
    );
    expect(placed, isFalse);
  });
}
