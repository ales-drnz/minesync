// How full the disk is.
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

/// Disk color: error below the threshold, warning below double.
MsStatusTone diskTone(DiskInfo d) => d.free < d.minFree
    ? MsStatusTone.err
    : d.free < d.minFree * 2
    ? MsStatusTone.warn
    : MsStatusTone.ok;

/// Share of disk used, 0–1.
double diskUsed(DiskInfo d) => d.total <= 0 ? 0 : (1 - d.free / d.total).clamp(0.0, 1.0);
