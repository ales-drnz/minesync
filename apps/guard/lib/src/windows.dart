// kernel32 calls via FFI (Windows only, resolved lazily). Written by hand
// with dart:ffi and package:ffi to avoid depending on package:win32: only a
// few functions and two fixed-offset structures are needed (64-bit only).
import 'dart:ffi';

import 'package:ffi/ffi.dart';

final DynamicLibrary _k32 = DynamicLibrary.open('kernel32.dll');

final int Function(Pointer<Void>, Pointer<Utf16>) _createJobObject = _k32
    .lookupFunction<
      IntPtr Function(Pointer<Void>, Pointer<Utf16>),
      int Function(Pointer<Void>, Pointer<Utf16>)
    >('CreateJobObjectW');
final int Function(int, int, Pointer<Void>, int) _setInformationJobObject = _k32
    .lookupFunction<
      Int32 Function(IntPtr, Int32, Pointer<Void>, Uint32),
      int Function(int, int, Pointer<Void>, int)
    >('SetInformationJobObject');
final int Function(int, int, Pointer<Void>, int, Pointer<Uint32>) _queryInformationJobObject = _k32
    .lookupFunction<
      Int32 Function(IntPtr, Int32, Pointer<Void>, Uint32, Pointer<Uint32>),
      int Function(int, int, Pointer<Void>, int, Pointer<Uint32>)
    >('QueryInformationJobObject');
final int Function(int, int) _assignProcessToJobObject = _k32
    .lookupFunction<Int32 Function(IntPtr, IntPtr), int Function(int, int)>(
      'AssignProcessToJobObject',
    );
final int Function() _getCurrentProcess = _k32.lookupFunction<IntPtr Function(), int Function()>(
  'GetCurrentProcess',
);
final int Function(int, int, int) openProcess = _k32
    .lookupFunction<IntPtr Function(Uint32, Int32, Uint32), int Function(int, int, int)>(
      'OpenProcess',
    );
final int Function(int, int) waitForSingleObject = _k32
    .lookupFunction<Uint32 Function(IntPtr, Uint32), int Function(int, int)>('WaitForSingleObject');
final int Function(int, int) _terminateProcess = _k32
    .lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>('TerminateProcess');
final int Function(int) closeHandle = _k32
    .lookupFunction<Int32 Function(IntPtr), int Function(int)>('CloseHandle');

const int synchronize = 0x00100000;
const int _processTerminate = 0x0001;
const int waitObject0 = 0;

const int _jobObjectBasicProcessIdList = 3;
const int _jobObjectExtendedLimitInformation = 9;
const int _killOnJobClose = 0x2000;
const int _breakawayOk = 0x0800;

/// Creates a kill-on-close job and puts the current process in it: children
/// inherit it, and when the job's last handle closes (that is, when the
/// guard dies, in any way) the kernel terminates the whole tree.
/// Returns the handle (never to be closed) or 0 on error.
int createKillOnCloseJobForSelf() {
  final job = _createJobObject(nullptr, nullptr);
  if (job == 0) return 0;
  // 64-bit JOBOBJECT_EXTENDED_LIMIT_INFORMATION: 144 bytes, with
  // BasicLimitInformation.LimitFlags at offset 16.
  final info = calloc<Uint8>(144);
  try {
    (info + 16).cast<Uint32>().value = _killOnJobClose | _breakawayOk;
    if (_setInformationJobObject(job, _jobObjectExtendedLimitInformation, info.cast(), 144) == 0) {
      closeHandle(job);
      return 0;
    }
  } finally {
    calloc.free(info);
  }
  if (_assignProcessToJobObject(job, _getCurrentProcess()) == 0) {
    closeHandle(job);
    return 0;
  }
  return job;
}

/// PIDs of the processes in the job (including the caller).
List<int> jobPids(int job) {
  // JOBOBJECT_BASIC_PROCESS_ID_LIST: 2 DWORDs followed by 8-byte ULONG_PTRs.
  const cap = 1024;
  const size = 8 + 8 * cap;
  final buf = calloc<Uint8>(size);
  try {
    if (_queryInformationJobObject(job, _jobObjectBasicProcessIdList, buf.cast(), size, nullptr) ==
        0) {
      return const [];
    }
    final n = (buf + 4).cast<Uint32>().value;
    final ids = (buf + 8).cast<Uint64>();
    return [for (var i = 0; i < n; i++) ids[i]];
  } finally {
    calloc.free(buf);
  }
}

/// Alive = openable and not yet signalled.
bool winAlive(int pid) {
  final h = openProcess(synchronize, 0, pid);
  if (h == 0) return false;
  try {
    return waitForSingleObject(h, 0) != waitObject0;
  } finally {
    closeHandle(h);
  }
}

/// TerminateProcess with exit code 1; no error if the process is gone.
void winTerminate(int pid) {
  final h = openProcess(_processTerminate, 0, pid);
  if (h == 0) return;
  _terminateProcess(h, 1);
  closeHandle(h);
}
