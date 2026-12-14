// The guard binary: starts the Minecraft server as its own child and bridges
// it to the app (protocol in lib/src/protocol.dart). CI compiles it with
// `dart compile exe`.
import 'package:minesync_guard/src/guard.dart';

void main(List<String> argv) => runGuard(argv);
