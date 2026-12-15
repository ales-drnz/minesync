// Small native calls the launcher and the app need, through FFI. Every
// function is a no-op where it does not apply, and never throws: they only
// improve what the user sees, they are not needed to start.
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

/// ASFW_ANY: any process may take the foreground.
const asfwAny = -1;

typedef _AllowC = Int32 Function(Uint32);
typedef _AllowD = int Function(int);

/// Windows lets only the process the user is interacting with bring a window
/// to the front: everyone else gets a flashing taskbar button. A launcher or
/// a second instance started by a click holds that right for a moment and
/// passes it on with this, before asking the running app to show itself.
/// [processId] is the process to allow, or [asfwAny].
bool allowSetForegroundWindow(int processId) {
  if (!Platform.isWindows) return false;
  try {
    final f = DynamicLibrary.open(
      'user32.dll',
    ).lookupFunction<_AllowC, _AllowD>('AllowSetForegroundWindow');
    return f(processId & 0xffffffff) != 0;
  } on Object {
    return false;
  }
}

typedef _MessageBoxC = Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Utf16>, Uint32);
typedef _MessageBoxD = int Function(int, Pointer<Utf16>, Pointer<Utf16>, int);

const _mbIconError = 0x10;
const _mbSetForeground = 0x10000;
const _mbTopmost = 0x40000;

/// Name of the file [crashNote] writes, in the system temporary folder.
const crashNoteName = 'minesync-launcher-crash.log';

/// Last resort for an error before the launcher knows its folder (and its
/// log): appended to [crashNoteName] in the temporary folder. Never throws.
void crashNote(String text) {
  try {
    File(
      '${Directory.systemTemp.path}${Platform.pathSeparator}$crashNoteName',
    ).writeAsStringSync('${DateTime.now().toIso8601String()} $text\n', mode: FileMode.append);
  } on Object {
    // nowhere to write
  }
}

/// Who reads the launcher's stdout.
enum StdoutReader {
  /// A real terminal: someone started it from a shell.
  terminal,

  /// A pipe: tests, CI, a script.
  pipe,

  /// Nobody: /dev/null (Finder, Dock, launchd), a file, or no standard
  /// handles at all (Windows shortcut, Start menu).
  nobody,
}

/// Dart's [stdioType] is not enough: it calls every character device a
/// terminal, /dev/null included (what Finder gives an app), and on Windows
/// it throws when the process has no standard handles (started from a
/// shortcut). [Stdout.hasTerminal] asks isatty instead.
StdoutReader stdoutReader() {
  if (Platform.isWindows) return _windowsStdoutReader();
  try {
    if (stdout.hasTerminal) return StdoutReader.terminal;
    if (stdioType(stdout) == StdioType.pipe) return StdoutReader.pipe;
  } on Object {
    // no standard handles: nobody reads
  }
  return StdoutReader.nobody;
}

typedef _GetStdHandleC = IntPtr Function(Uint32);
typedef _GetStdHandleD = int Function(int);
typedef _HandleC = Uint32 Function(IntPtr);
typedef _HandleD = int Function(int);
typedef _HandleOutC = Int32 Function(IntPtr, Pointer<Uint32>);
typedef _HandleOutD = int Function(int, Pointer<Uint32>);
typedef _PipeInfoC =
    Int32 Function(IntPtr, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>);
typedef _PipeInfoD =
    int Function(int, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>, Pointer<Uint32>);

/// Windows: Dart calls "pipe" a handle that is not there. A GUI program
/// started by another one (PowerShell's Start-Process) can get the value
/// of its parent's handle, which means nothing in its own process: every
/// write then fails (CI e2e). The handle is asked directly: a console
/// answers GetConsoleMode, a pipe GetNamedPipeInfo; anything else, no
/// handle, or a file, is nobody.
StdoutReader _windowsStdoutReader() {
  try {
    final k = DynamicLibrary.open('kernel32.dll');
    final h = k.lookupFunction<_GetStdHandleC, _GetStdHandleD>('GetStdHandle')(-11 & 0xffffffff);
    if (h == 0 || h == -1) return StdoutReader.nobody;
    final type = k.lookupFunction<_HandleC, _HandleD>('GetFileType')(h);
    final out = calloc<Uint32>();
    try {
      if (type == 2) {
        // FILE_TYPE_CHAR: a console, or NUL
        final console = k.lookupFunction<_HandleOutC, _HandleOutD>('GetConsoleMode')(h, out);
        return console != 0 ? StdoutReader.terminal : StdoutReader.nobody;
      }
      if (type == 3) {
        // FILE_TYPE_PIPE
        final info = k.lookupFunction<_PipeInfoC, _PipeInfoD>('GetNamedPipeInfo');
        return info(h, out, nullptr, nullptr, nullptr) != 0
            ? StdoutReader.pipe
            : StdoutReader.nobody;
      }
      return StdoutReader.nobody;
    } finally {
      calloc.free(out);
    }
  } on Object {
    return StdoutReader.nobody;
  }
}

/// Shows [message] in a native dialog and waits for the user to close it.
/// For the errors that would otherwise leave nothing on screen: the Windows
/// launcher has no console, and on macOS it has no Dock icon. Only when
/// nobody reads stdout (started from a shortcut, the Start menu or the
/// Finder): from a terminal or a pipe (tests, CI) the line printed there is
/// enough and a dialog would block. Nothing on Linux, where the launcher runs
/// from a terminal or the AppImage and the log has the details.
/// Returns what happened, for the log: whether the dialog was shown,
/// skipped, or failed and why.
Future<String> showFatalError(String title, String message) async {
  try {
    final out = stdoutReader();
    if (out != StdoutReader.nobody) return 'dialog skipped: stdout is a ${out.name}';
    if (Platform.isWindows) {
      final box = DynamicLibrary.open(
        'user32.dll',
      ).lookupFunction<_MessageBoxC, _MessageBoxD>('MessageBoxW');
      final t = title.toNativeUtf16();
      final m = message.toNativeUtf16();
      try {
        box(0, m, t, _mbIconError | _mbSetForeground | _mbTopmost);
      } finally {
        malloc
          ..free(t)
          ..free(m);
      }
      return 'dialog shown';
    } else if (Platform.isMacOS) {
      String q(String s) => '"${s.replaceAll(r'\', r'\\').replaceAll('"', r'\"')}"';
      final r = await Process.run('osascript', [
        '-e',
        'display alert ${q(title)} message ${q(message)} as critical',
      ]);
      return r.exitCode == 0
          ? 'dialog shown'
          : 'dialog failed: osascript ${r.exitCode} ${'${r.stderr}'.trim()}';
    }
    return 'no dialog on this system';
  } on Object catch (e) {
    // nothing else to try: the log has the details
    return 'dialog failed: $e';
  }
}

/// macOS: removes com.apple.quarantine from [dir] and everything in it.
/// The starting version is copied out of MineSync.app with File.copy, which
/// on macOS copies extended attributes too: from a downloaded dmg the copy
/// would be quarantined and Gatekeeper would assess (and, unsigned, refuse)
/// the inner app on its first start. No-op elsewhere; never throws.
Future<void> clearQuarantine(String dir, {void Function(String)? log}) async {
  if (!Platform.isMacOS) return;
  try {
    final r = await Process.run('/usr/bin/xattr', ['-dr', 'com.apple.quarantine', dir]);
    if (r.exitCode != 0) log?.call('xattr on $dir: ${r.stderr}'.trim());
  } on Object catch (e) {
    log?.call('xattr on $dir: $e');
  }
}

/// macOS, started by LaunchServices (Finder, Dock, Launchpad, Spotlight):
/// the launcher must not stay the process LaunchServices knows. While it
/// lives, opening MineSync.app again does not start a new process but sends
/// a "reopen" event to it, and a Dart process never reads Apple events: the
/// click does nothing. So it goes on in a detached child (which
/// LaunchServices does not track) and exits; the next open starts a new
/// launcher, which asks the running app to show itself. Not from a terminal
/// or a pipe (development, tests) and not twice.
bool shouldDetach({
  required bool macOS,
  required Map<String, String> env,
  required StdoutReader Function() stdout,
}) => macOS && env['MINESYNC_DETACHED'] != '1' && stdout() == StdoutReader.nobody;
