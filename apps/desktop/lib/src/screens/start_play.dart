// The «Play» action, shared by the home, the server page and its dialogs.
import 'package:ms_protocol/ms_protocol.dart';

import '../state/app_state.dart';

/// Play on [id]: links the proposed folder if needed, stops the
/// prefetch and starts the session (with [force] it takes the lock from its
/// holder: [expect] is the owner shown in the confirmation, and if the lock
/// has meanwhile passed to someone else it is not taken away). If the
/// session cannot start from here (e.g. one is already running) we still go
/// to its screen, which explains what is happening.
Future<void> startPlay(AppState app, String id, {bool force = false, LockHolder? expect}) async {
  final ss = app.spaceState(id);
  if (!ss.linked) await ss.linkTo(ss.suggestedFolder);
  await ss.settle();
  try {
    await app.play(id, force: force, expect: expect);
  } on StateError {
    app.go(ServerRoute(id));
  }
}
