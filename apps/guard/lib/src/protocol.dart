// Protocol between the app and the guard: one JSON line per message, in
// UTF-8, on the guard's standard pipes. The "t" field gives the type.
//
// App → guard (guard's stdin):
//   {"t":"cmd","l":"say hello","id":7,"ttl":5000}
//       line for the server console. "id" (optional) asks for an ack/nack
//       outcome; "ttl" (ms, optional) drops the command if it has not been
//       sent that long after it was received.
//   {"t":"stop"}   clean stop: "stop" on the console and the server's stdin
//                  closed; kill after the console's grace of silence
//                  (--grace, restarts at every line) or after the cap
//                  (--grace-max)
//   {"t":"kill"}   immediate kill of the tree
//   A line that is not JSON goes to the console as it is.
//
// Guard → app (guard's stdout):
//   {"t":"started","pid":N,"guard":N,"contain":{...}}  server started
//   {"t":"o","l":"...","ts":MS}   line from the server's stdout (ts: epoch ms)
//   {"t":"e","l":"...","ts":MS}   line from the server's stderr
//   {"t":"ack","id":N}            command written to the server's stdin
//   {"t":"nack","id":N,"why":"timeout"|"closed"|"full"}
//   {"t":"state","s":"stopping","trigger":"..."}
//   {"t":"diag","m":"..."}        plain-text diagnostics
//   {"t":"exit","code":N|null,"reason":"...","trigger":"..."|null,"forced":bool,
//    "gaveUp":true (only if so)}
//       last message: the server and its whole tree are gone; with "gaveUp"
//       the guard stopped trying to kill what is left of it.
//       reason: exited | stopped | killed | start-failed | parent-dead-at-start
//
// Stop triggers: app, app-kill, stdin-eof, stdin-error, parent-dead,
// pdeathsig, sigterm.

/// Message types app → guard.
abstract final class AppMsg {
  static const cmd = 'cmd';
  static const stop = 'stop';
  static const kill = 'kill';
}

/// Message types guard → app.
abstract final class GuardMsg {
  static const started = 'started';
  static const out = 'o';
  static const err = 'e';
  static const ack = 'ack';
  static const nack = 'nack';
  static const state = 'state';
  static const diag = 'diag';
  static const exit = 'exit';
}

/// Values of "reason" in the exit message.
abstract final class ExitReason {
  /// The server exited on its own (crash, or "stop" written as a command).
  static const exited = 'exited';

  /// Stop requested and the server exited within the grace.
  static const stopped = 'stopped';

  /// Tree killed: explicit kill or grace expired.
  static const killed = 'killed';

  /// The guard could not start the server.
  static const startFailed = 'start-failed';

  /// The app was already dead when the guard started: nothing started.
  static const parentDeadAtStart = 'parent-dead-at-start';
}

/// Exit code of the guard process.
abstract final class GuardExitCode {
  static const ok = 0;
  static const startFailed = 2;
  static const parentDead = 3;
  static const usage = 64;
}
