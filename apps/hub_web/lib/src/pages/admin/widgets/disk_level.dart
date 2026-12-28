// How full the disk is.
import 'package:ms_protocol/ms_protocol.dart';
import 'package:ms_ui/ms_ui.dart';

/// Disk color: error below the threshold, warning below double.
MsTone diskTone(DiskInfo d) => d.free < d.minFree
    ? MsTone.error
    : d.free < d.minFree * 2
    ? MsTone.stale
    : MsTone.free;

/// Share of disk used, 0–1.
double diskUsed(DiskInfo d) => d.total <= 0 ? 0 : (1 - d.free / d.total).clamp(0.0, 1.0);
