// Subsystem of a Windows executable (PE). `dart compile exe` always produces
// a console program: started from a shortcut it would open a black window
// next to the app. The distributed launcher is marked as a GUI program by
// changing one header field (the Authenticode signature is applied after).
import 'dart:typed_data';

const peSubsystemGui = 2;
const peSubsystemConsole = 3;

/// Offset of the Subsystem field in the optional header (same for PE32 and
/// PE32+).
int _subsystemOffset(Uint8List exe) {
  if (exe.length < 0x40 || exe[0] != 0x4d || exe[1] != 0x5a) {
    throw const FormatException('not a Windows executable (MZ missing)');
  }
  final pe = ByteData.sublistView(exe).getUint32(0x3c, Endian.little);
  if (pe + 24 + 70 > exe.length ||
      exe[pe] != 0x50 ||
      exe[pe + 1] != 0x45 ||
      exe[pe + 2] != 0 ||
      exe[pe + 3] != 0) {
    throw const FormatException('invalid PE header');
  }
  final magic = ByteData.sublistView(exe).getUint16(pe + 24, Endian.little);
  if (magic != 0x10b && magic != 0x20b) throw const FormatException('optional header');
  return pe + 24 + 68;
}

/// Subsystem declared by [exe].
int peSubsystem(Uint8List exe) =>
    ByteData.sublistView(exe).getUint16(_subsystemOffset(exe), Endian.little);

/// Sets the subsystem of [exe] (modifies the bytes in place).
void setPeSubsystem(Uint8List exe, int subsystem) =>
    ByteData.sublistView(exe).setUint16(_subsystemOffset(exe), subsystem, Endian.little);
