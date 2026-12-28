// The connection to the hub, and the hub that is out of reach.
import 'lang.dart';

abstract final class LinkStrings {
  static LinkStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  /// Homelab, 42 ms; without [hub] where its name is beside it already.
  String online(String? hub, int? latencyMs);
  String get onlineTip;
  String get connecting;
  String get offline;

  /// Why it matters and what to check; [inApp] on the PC that plays, false on
  /// a page that only shows. [retryIn] is in seconds, null while trying.
  String offlineText({required bool inApp, int? retryIn});
}

final class _It implements LinkStrings {
  const _It();
  @override
  String online(String? hub, int? latencyMs) => _online(hub, latencyMs);
  @override
  String get onlineTip => 'Aggiornamenti in tempo reale attivi';
  @override
  String get connecting => 'Connessione…';
  @override
  String get offline => 'Hub non raggiungibile';
  @override
  String offlineText({required bool inApp, int? retryIn}) => [
    if (inApp)
      'I mondi su questo PC sono al sicuro. Per giocare serve l\'hub: controlla che ZeroTier sia '
          'attivo.'
    else
      'Controlla che ZeroTier sia attivo su questo dispositivo.',
    retryIn == null ? 'Nuovo tentativo in corso.' : 'Nuovo tentativo tra $retryIn s.',
    if (!inApp) 'I dati mostrati sono gli ultimi ricevuti.',
  ].join(' ');
}

final class _En implements LinkStrings {
  const _En();
  @override
  String online(String? hub, int? latencyMs) => _online(hub, latencyMs);
  @override
  String get onlineTip => 'Real-time updates on';
  @override
  String get connecting => 'Connecting…';
  @override
  String get offline => 'Hub not reachable';
  @override
  String offlineText({required bool inApp, int? retryIn}) => [
    if (inApp)
      'The worlds on this PC are safe. Playing requires the hub: check that ZeroTier is running.'
    else
      'Check that ZeroTier is running on this device.',
    retryIn == null ? 'Trying again now.' : 'Retrying in $retryIn s.',
    if (!inApp) 'The data shown is the last received.',
  ].join(' ');
}

String _online(String? hub, int? latencyMs) {
  final parts = [?hub, if (latencyMs != null) '$latencyMs ms'];
  return parts.isEmpty ? 'Online' : parts.join(', ');
}
