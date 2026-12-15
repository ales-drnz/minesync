// Whether the system tray icon is really there. tray_manager reports success
// even when it is not: on Windows it ignores the result of LoadImage and of
// Shell_NotifyIcon(NIM_ADD); on Linux AppIndicator "works" with nobody
// showing it (GNOME without the extension). The icon decides what closing the
// window does: hide into the tray or minimize. Hiding into a tray that is not
// there makes the app vanish, with no way back but the task manager.
import 'dart:async';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

/// What [checkTray] asks the system. Each probe returns null when it cannot
/// tell: unknown counts as present, as before this check existed.
final class TrayProbes {
  const TrayProbes({required this.areaPresent, required this.iconLoads, required this.iconPlaced});

  /// Something that shows icons: the taskbar (Windows), a StatusNotifier
  /// host (Linux).
  final bool? Function() areaPresent;

  /// The icon file can be loaded.
  final bool? Function() iconLoads;

  /// Our icon is in the area, after setIcon.
  final bool? Function() iconPlaced;

  static TrayProbes forPlatform(String iconAsset) {
    if (Platform.isWindows) {
      final icon = p.join(
        p.dirname(Platform.resolvedExecutable),
        'data',
        'flutter_assets',
        iconAsset,
      );
      return TrayProbes(
        areaPresent: _Win.taskbarPresent,
        iconLoads: () => _Win.iconLoads(icon),
        iconPlaced: _Win.iconPlaced,
      );
    }
    if (Platform.isLinux) {
      return TrayProbes(areaPresent: _linuxWatcher, iconLoads: () => null, iconPlaced: () => null);
    }
    return TrayProbes(areaPresent: () => null, iconLoads: () => null, iconPlaced: () => null);
  }
}

/// Throws [StateError] if the icon is not available.
///
/// Before setIcon: the area must exist (at login the taskbar may come a few
/// seconds after the app: [areaWait]) and the icon file must load. After
/// [place]: the icon must be in the area, polled for [placeWait].
Future<void> checkTray(
  TrayProbes probes,
  Future<void> Function() place, {
  Duration areaWait = const Duration(seconds: 15),
  Duration placeWait = const Duration(seconds: 3),
  Duration poll = const Duration(milliseconds: 250),
}) async {
  Future<bool> until(bool? Function() probe, Duration wait) async {
    final deadline = DateTime.now().add(wait);
    while (true) {
      final r = probe();
      if (r ?? true) return true;
      if (DateTime.now().isAfter(deadline)) return false;
      await Future<void>.delayed(poll);
    }
  }

  if (!await until(probes.areaPresent, areaWait)) {
    throw StateError('no system tray area');
  }
  if (!(probes.iconLoads() ?? true)) throw StateError('tray icon file does not load');
  await place();
  if (!await until(probes.iconPlaced, placeWait)) {
    throw StateError('tray icon not added by the system');
  }
}

/// Linux: a StatusNotifier host is running (KDE, GNOME with the AppIndicator
/// extension, most panels). Without gdbus: unknown.
bool? _linuxWatcher() {
  try {
    final r = Process.runSync('gdbus', [
      'call',
      '--session',
      '--dest',
      'org.freedesktop.DBus',
      '--object-path',
      '/org/freedesktop/DBus',
      '--method',
      'org.freedesktop.DBus.NameHasOwner',
      'org.kde.StatusNotifierWatcher',
    ]);
    if (r.exitCode != 0) return null;
    final out = (r.stdout as String).trim();
    if (out.contains('true')) return true;
    if (out.contains('false')) return false;
    return null;
  } on Object {
    return null;
  }
}

final class _NotifyIconId extends Struct {
  @Uint32()
  external int cbSize;
  @IntPtr()
  external int hWnd;
  @Uint32()
  external int uID;
  @Array(16)
  external Array<Uint8> guidItem;
}

typedef _FindWindowExC = IntPtr Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Utf16>);
typedef _FindWindowExD = int Function(int, int, Pointer<Utf16>, Pointer<Utf16>);
typedef _ThreadPidC = Uint32 Function(IntPtr, Pointer<Uint32>);
typedef _ThreadPidD = int Function(int, Pointer<Uint32>);
typedef _LoadImageC = IntPtr Function(IntPtr, Pointer<Utf16>, Uint32, Int32, Int32, Uint32);
typedef _LoadImageD = int Function(int, Pointer<Utf16>, int, int, int, int);
typedef _DestroyIconC = Int32 Function(IntPtr);
typedef _DestroyIconD = int Function(int);
typedef _GetRectC = Int32 Function(Pointer<_NotifyIconId>, Pointer<Int32>);
typedef _GetRectD = int Function(Pointer<_NotifyIconId>, Pointer<Int32>);

/// Windows probes. Any FFI failure gives null (unknown).
abstract final class _Win {
  static DynamicLibrary get _user32 => DynamicLibrary.open('user32.dll');

  static int _findWindow(String cls, {int after = 0}) {
    final f = _user32.lookupFunction<_FindWindowExC, _FindWindowExD>('FindWindowExW');
    final c = cls.toNativeUtf16();
    try {
      return f(0, after, c, nullptr);
    } finally {
      malloc.free(c);
    }
  }

  static bool? taskbarPresent() {
    try {
      return _findWindow('Shell_TrayWnd') != 0;
    } on Object {
      return null;
    }
  }

  static bool? iconLoads(String path) {
    try {
      final load = _user32.lookupFunction<_LoadImageC, _LoadImageD>('LoadImageW');
      final destroy = _user32.lookupFunction<_DestroyIconC, _DestroyIconD>('DestroyIcon');
      final c = path.toNativeUtf16();
      try {
        // IMAGE_ICON, small icon size, LR_LOADFROMFILE: as tray_manager does
        final h = load(0, c, 1, 16, 16, 0x10);
        if (h == 0) return false;
        destroy(h);
        return true;
      } finally {
        malloc.free(c);
      }
    } on Object {
      return null;
    }
  }

  /// The main window of this process: tray_manager registers the icon on it
  /// with uID 1.
  static int _ownWindow() {
    final threadPid = _user32.lookupFunction<_ThreadPidC, _ThreadPidD>('GetWindowThreadProcessId');
    final out = calloc<Uint32>();
    try {
      var h = 0;
      while (true) {
        h = _findWindow('FLUTTER_RUNNER_WIN32_WINDOW', after: h);
        if (h == 0) return 0;
        threadPid(h, out);
        if (out.value == pid) return h;
      }
    } finally {
      calloc.free(out);
    }
  }

  static bool? iconPlaced() {
    try {
      final hwnd = _ownWindow();
      if (hwnd == 0) return null;
      final getRect = DynamicLibrary.open(
        'shell32.dll',
      ).lookupFunction<_GetRectC, _GetRectD>('Shell_NotifyIconGetRect');
      final id = calloc<_NotifyIconId>();
      final rect = calloc<Int32>(4);
      try {
        id.ref
          ..cbSize = sizeOf<_NotifyIconId>()
          ..hWnd = hwnd
          ..uID = 1;
        return getRect(id, rect) == 0; // S_OK
      } finally {
        calloc
          ..free(id)
          ..free(rect);
      }
    } on Object {
      return null;
    }
  }
}
