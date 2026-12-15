// Writes what the launcher thinks reads its stdout into the file named by
// the first argument (format_test.dart runs it with stdout redirected).
import 'dart:io';

import 'package:minesync_launcher/minesync_launcher.dart';

void main(List<String> args) => File(args.first).writeAsStringSync(stdoutReader().name);
