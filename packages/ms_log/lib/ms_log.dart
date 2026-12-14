/// Log comune di MineSync: `package:logging` come API, un file JSON Lines
/// per processo con rotazione, redazione, marker delle chiusure non pulite,
/// testo «Copia dettagli» e pacchetto di diagnostica.
library;

export 'package:logging/logging.dart' show Logger, Level, LogRecord;

export 'src/marker.dart';
export 'src/paths.dart';
export 'src/record.dart';
export 'src/redact.dart';
export 'src/report.dart';
export 'src/sink.dart';
