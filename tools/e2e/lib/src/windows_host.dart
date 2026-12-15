// Windows: the per-user installer, MineSync.exe as the Start menu starts
// it, processes found by their executable path, and the window read and
// driven through user32 (no accessibility API needed).
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';
import 'dart:math';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'host.dart';
import 'wait.dart';

final class WindowsHost extends Host {
  WindowsHost(super.cfg);

  @override
  String get root => p.join(env['LOCALAPPDATA']!, 'MineSync');

  @override
  String get configDir => p.join(env['APPDATA']!, 'MineSync');

  String get launcherExe => p.join(root, 'MineSync.exe');

  @override
  final WindowProbe windows = Win32Probe();

  var _setups = 0;

  /// Runs the installer silently; returns its log.
  Future<String> runSetup() async {
    final log = p.join(cfg.out, 'setup-${++_setups}.log');
    final r = await Process.run(cfg.package('-windows-x64-setup.exe'), [
      '/VERYSILENT',
      '/SUPPRESSMSGBOXES',
      '/NORESTART',
      '/SP-',
      '/LOG=$log',
    ]);
    final text = File(log).existsSync() ? File(log).readAsStringSync() : '';
    if (r.exitCode != 0) throw TestFailureText('setup exited with ${r.exitCode}:\n$text');
    return text;
  }

  @override
  Future<void> install() => runSetup();

  @override
  /// Through ShellExecute, as Explorer starts it: no console handles are
  /// inherited (started from here directly, the launcher would see the
  /// test's pipes as its stdout and behave as under a terminal).
  @override
  Future<void> launch({List<String> args = const []}) async {
    String q(String s) => "'${s.replaceAll("'", "''")}'";
    final argList = args.isEmpty ? '' : ' -ArgumentList ${args.map(q).join(',')}';
    // a launcher gone within seconds never got to start the app: say why
    // here instead of timing out later
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      '\$p = Start-Process -FilePath ${q(launcherExe)}$argList -PassThru; '
          'Start-Sleep -Seconds 3; '
          "if (\$p.HasExited) { 'exited ' + \$p.ExitCode } else { 'running ' + \$p.Id }",
    ]);
    final out = '${r.stdout}'.trim();
    // 76: a second launcher that passed the request to the running app
    if (r.exitCode != 0 || !(out.startsWith('running') || out == 'exited 76')) {
      throw TestFailureText(
        'launcher started through Start-Process: $out ${r.stderr}\n'
        'launcher.log:\n${launcherLog.sinceMark}',
      );
    }
  }

  @override
  Future<String> processDump() async {
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      "Get-CimInstance Win32_Process | Where-Object { \$_.ExecutablePath -like '*MineSync*' } | "
          'Format-Table -AutoSize ProcessId,ParentProcessId,CommandLine | Out-String -Width 400',
    ]);
    return '${r.stdout}';
  }

  Future<List<({int pid, String path})>> _processes() async {
    final r = await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      'Get-CimInstance Win32_Process | Where-Object ExecutablePath | '
          'Select-Object ProcessId,ExecutablePath | ConvertTo-Json -Compress',
    ]);
    final out = (r.stdout as String).trim();
    if (out.isEmpty) return const [];
    final j = jsonDecode(out);
    final list = j is List ? j : [j];
    return [
      for (final e in list.cast<Map<String, Object?>>())
        (pid: e['ProcessId']! as int, path: (e['ExecutablePath']! as String).toLowerCase()),
    ];
  }

  @override
  Future<List<int>> launcherPids() async {
    final exe = launcherExe.toLowerCase();
    return [
      for (final x in await _processes())
        if (x.path == exe) x.pid,
    ];
  }

  @override
  Future<List<int>> appPids() async {
    final dir = '${p.join(root, 'versions').toLowerCase()}\\';
    return [
      for (final x in await _processes())
        if (x.path.startsWith(dir) && x.path.endsWith('minesync_desktop.exe')) x.pid,
    ];
  }

  @override
  Future<void> kill(int pid) async {
    await Process.run('taskkill', ['/F', '/PID', '$pid']);
  }

  /// Whether Explorer's taskbar (and so the notification area) exists.
  bool get hasTaskbar => _findWindow('Shell_TrayWnd') != 0;

  Future<void> stopExplorer() async {
    await Process.run('taskkill', ['/F', '/IM', 'explorer.exe']);
    await waitFor('taskbar gone', () => !hasTaskbar, timeout: const Duration(seconds: 20));
  }

  Future<void> startExplorer() async {
    await Process.start('explorer.exe', const [], mode: ProcessStartMode.detached);
    await waitFor('taskbar back', () => hasTaskbar, timeout: const Duration(seconds: 60));
  }

  /// The visible message box of process [pid], if any.
  int fatalDialog(int pid) =>
      _windowsOf(pid, '#32770').where((h) => _isWindowVisible(h) != 0).firstOrNull ?? 0;

  void closeWindow(int hwnd) => _postMessage(hwnd, _wmClose, 0, 0);

  /// Saves a screenshot of the whole desktop (best effort).
  Future<void> screenshot(String name) async {
    final file = p.join(cfg.out, '$name.png');
    await Process.run('powershell', [
      '-NoProfile',
      '-Command',
      'Add-Type -AssemblyName System.Windows.Forms,System.Drawing; '
          '\$b = [System.Windows.Forms.SystemInformation]::VirtualScreen; '
          '\$i = New-Object System.Drawing.Bitmap \$b.Width, \$b.Height; '
          '\$g = [System.Drawing.Graphics]::FromImage(\$i); '
          '\$g.CopyFromScreen(\$b.Left, \$b.Top, 0, 0, \$i.Size); '
          "\$i.Save('$file')",
    ]);
  }
}

final class Win32Probe implements WindowProbe {
  @override
  Future<AppWindow?> find(int pid) async {
    final h = _windowsOf(pid, _flutterClass).firstOrNull;
    if (h == null) return null;
    return using((arena) {
      final r = arena<_Rect>();
      _getWindowRect(h, r);
      final mi = arena<_MonitorInfo>()..ref.cbSize = sizeOf<_MonitorInfo>();
      _getMonitorInfo(_monitorFromWindow(h, _monitorDefaultToNearest), mi);
      final m = mi.ref.rcMonitor;
      final iconic = _isIconic(h) != 0;
      return AppWindow(
        visible: _isWindowVisible(h) != 0 && !iconic,
        minimized: iconic,
        rect: Rectangle(r.ref.left, r.ref.top, r.ref.right - r.ref.left, r.ref.bottom - r.ref.top),
        screen: Rectangle(m.left, m.top, m.right - m.left, m.bottom - m.top),
        foreground: _getForegroundWindow() == h,
      );
    });
  }

  @override
  Future<void> hide(int pid) async {
    for (final h in _windowsOf(pid, _flutterClass)) {
      _showWindow(h, _swHide);
    }
  }

  @override
  Future<void> close(int pid) async {
    for (final h in _windowsOf(pid, _flutterClass)) {
      _postMessage(h, _wmClose, 0, 0);
    }
  }
}

// --- user32 --------------------------------------------------------------------

const _flutterClass = 'FLUTTER_RUNNER_WIN32_WINDOW';
const _wmClose = 0x0010;
const _swHide = 0;
const _monitorDefaultToNearest = 2;

final class _Rect extends Struct {
  @Int32()
  external int left;
  @Int32()
  external int top;
  @Int32()
  external int right;
  @Int32()
  external int bottom;
}

final class _MonitorInfo extends Struct {
  @Uint32()
  external int cbSize;
  external _Rect rcMonitor;
  external _Rect rcWork;
  @Uint32()
  external int dwFlags;
}

typedef _EnumProc = Int32 Function(IntPtr hwnd, IntPtr param);

final _user32 = DynamicLibrary.open('user32.dll');
final _enumWindows = _user32
    .lookupFunction<
      Int32 Function(Pointer<NativeFunction<_EnumProc>>, IntPtr),
      int Function(Pointer<NativeFunction<_EnumProc>>, int)
    >('EnumWindows');
final _getWindowThreadProcessId = _user32
    .lookupFunction<Uint32 Function(IntPtr, Pointer<Uint32>), int Function(int, Pointer<Uint32>)>(
      'GetWindowThreadProcessId',
    );
final _getClassName = _user32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<Utf16>, Int32),
      int Function(int, Pointer<Utf16>, int)
    >('GetClassNameW');
final _isWindowVisible = _user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>(
  'IsWindowVisible',
);
final _isIconic = _user32.lookupFunction<Int32 Function(IntPtr), int Function(int)>('IsIconic');
final _getWindowRect = _user32
    .lookupFunction<Int32 Function(IntPtr, Pointer<_Rect>), int Function(int, Pointer<_Rect>)>(
      'GetWindowRect',
    );
final _getForegroundWindow = _user32.lookupFunction<IntPtr Function(), int Function()>(
  'GetForegroundWindow',
);
final _showWindow = _user32.lookupFunction<Int32 Function(IntPtr, Int32), int Function(int, int)>(
  'ShowWindow',
);
final _postMessage = _user32
    .lookupFunction<
      Int32 Function(IntPtr, Uint32, IntPtr, IntPtr),
      int Function(int, int, int, int)
    >('PostMessageW');
final _monitorFromWindow = _user32
    .lookupFunction<IntPtr Function(IntPtr, Uint32), int Function(int, int)>('MonitorFromWindow');
final _getMonitorInfo = _user32
    .lookupFunction<
      Int32 Function(IntPtr, Pointer<_MonitorInfo>),
      int Function(int, Pointer<_MonitorInfo>)
    >('GetMonitorInfoW');
final _findWindowW = _user32
    .lookupFunction<
      IntPtr Function(Pointer<Utf16>, Pointer<Utf16>),
      int Function(Pointer<Utf16>, Pointer<Utf16>)
    >('FindWindowW');

int _findWindow(String cls) =>
    using((arena) => _findWindowW(cls.toNativeUtf16(allocator: arena), nullptr));

/// Top-level windows of process [pid] with window class [cls].
List<int> _windowsOf(int pid, String cls) {
  final found = <int>[];
  final name = calloc<Uint16>(256).cast<Utf16>();
  final owner = calloc<Uint32>();
  int visit(int hwnd, int _) {
    _getWindowThreadProcessId(hwnd, owner);
    if (owner.value == pid) {
      final n = _getClassName(hwnd, name, 256);
      if (n > 0 && name.toDartString(length: n) == cls) found.add(hwnd);
    }
    return 1;
  }

  final callback = NativeCallable<_EnumProc>.isolateLocal(visit, exceptionalReturn: 0);
  try {
    _enumWindows(callback.nativeFunction, 0);
  } finally {
    callback.close();
    calloc
      ..free(name)
      ..free(owner);
  }
  return found;
}
