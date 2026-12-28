// Result of the port test that the hub runs towards the PC of whoever hosts.
import 'package:ms_protocol/ms_protocol.dart';

import 'lang.dart';

abstract final class PortStrings {
  static PortStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  /// Label of the result.
  String state(PortState s);

  /// Line beside the label. [ago] is when the test ended (`FormatStrings.ago`).
  String detail(PortState s, int port, {String? ago});

  /// What to do about a closed port; [here] if this PC is the one hosting.
  String blockedHint(int port, {required bool here});

  String get retryTip;

  /// Notice once a new test has started.
  String get retrying;

  /// Why the hub did not start a new test, or null if [code] is not one of its
  /// expected refusals.
  String? refused(ErrorCode code);
}

final class _It implements PortStrings {
  const _It();
  @override
  String state(PortState s) => switch (s) {
    PortState.reachable => 'Porta raggiungibile',
    PortState.blocked => 'Porta chiusa',
    PortState.pending => 'Verifica della porta…',
    PortState.off => 'Verifica della porta disattivata',
  };
  @override
  String detail(PortState s, int port, {String? ago}) => switch (s) {
    PortState.reachable ||
    PortState.blocked => 'porta $port verificata dall\'hub${ago == null ? '' : ' $ago'}',
    PortState.pending => 'connessione dall\'hub alla porta $port in corso',
    PortState.off => 'disattivata sull\'hub, in Admin › Sessioni',
  };
  @override
  String blockedHint(int port, {required bool here}) => here
      ? 'L\'hub non riesce a collegarsi alla porta $port di questo PC: i giocatori potrebbero non '
            'riuscire a entrare. Controlla il firewall e che il server ascolti su questa porta.'
      : 'Porta $port non raggiungibile dall\'hub: controlla il firewall di chi ospita.';
  @override
  String get retryTip => 'Ripeti la verifica della porta';
  @override
  String get retrying => 'Nuova verifica della porta in corso.';
  @override
  String? refused(ErrorCode code) => switch (code) {
    ErrorCode.rateLimited => 'Verifica appena eseguita. Attendi qualche secondo.',
    ErrorCode.notLocked => 'Il server non è aperto: nessuna porta da verificare.',
    ErrorCode.featureOff => 'Verifica della porta disattivata sull\'hub.',
    _ => null,
  };
}

final class _En implements PortStrings {
  const _En();
  @override
  String state(PortState s) => switch (s) {
    PortState.reachable => 'Port reachable',
    PortState.blocked => 'Port closed',
    PortState.pending => 'Testing the port…',
    PortState.off => 'Port test off',
  };
  @override
  String detail(PortState s, int port, {String? ago}) => switch (s) {
    PortState.reachable ||
    PortState.blocked => 'port $port tested by the hub${ago == null ? '' : ' $ago'}',
    PortState.pending => 'the hub is trying to connect to port $port',
    PortState.off => 'turned off on the hub, in Admin › Sessions',
  };
  @override
  String blockedHint(int port, {required bool here}) => here
      ? 'The hub cannot connect to port $port on this PC: players may not be able to join. Check '
            'the firewall and that the server listens on this port.'
      : 'Port $port is not reachable from the hub: check the firewall of whoever hosts.';
  @override
  String get retryTip => 'Run the port test again';
  @override
  String get retrying => 'Testing the port again.';
  @override
  String? refused(ErrorCode code) => switch (code) {
    ErrorCode.rateLimited => 'The port was tested just now. Wait a few seconds.',
    ErrorCode.notLocked => 'The server is not open: no port to test.',
    ErrorCode.featureOff => 'The port test is turned off on the hub.',
    _ => null,
  };
}
