/// MineSync's shared log: `package:logging` as the API, one JSON Lines file
/// per process with rotation, redaction, unclean-shutdown markers, the
/// "Copia dettagli" text and the diagnostics bundle.
library;

export 'package:logging/logging.dart' show Logger, Level, LogRecord;

export 'src/marker.dart';
export 'src/paths.dart';
export 'src/record.dart';
export 'src/redact.dart';
export 'src/report.dart';
export 'src/sink.dart';
