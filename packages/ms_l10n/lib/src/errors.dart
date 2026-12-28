// Errors of the hub by code. The switch is exhaustive: a new code in
// ms_protocol does not compile until it has its text.
import 'package:ms_protocol/ms_protocol.dart';

import 'lang.dart';

abstract final class ErrorStrings {
  static ErrorStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  /// User text for a hub error. [details] is `ApiError.details` (e.g. who holds
  /// the lock).
  String api(ErrorCode code, Map<String, Object?> details);

  /// No answer from the hub.
  String get offline;

  /// Any other error, in its own words.
  String unexpected(String what);
}

String? _who(Map<String, Object?> d) {
  final l = d['lock'];
  return l is Map<String, Object?> ? l['name'] as String? : null;
}

Object? _d(Map<String, Object?> d, String k) => d[k] ?? '?';

final class _It implements ErrorStrings {
  const _It();
  @override
  String api(ErrorCode code, Map<String, Object?> details) => switch (code) {
    ErrorCode.badRequest =>
      details['field'] != null ? 'Valore non valido: ${details['field']}' : 'Richiesta non valida',
    ErrorCode.badPath => 'Percorso non valido: ${_d(details, 'path')}',
    ErrorCode.unauthenticated => 'Questo dispositivo non è nella rete dell\'hub',
    ErrorCode.forbidden => 'Solo un admin può farlo',
    ErrorCode.notFound => 'Non trovato: potrebbe essere stato eliminato',
    ErrorCode.spaceGone => 'Questo server è stato eliminato',
    ErrorCode.staleBase => 'Un altro salvataggio è arrivato nel frattempo. Ricarica e riprova',
    ErrorCode.massDelete => 'Il salvataggio toglierebbe troppi file',
    ErrorCode.locked =>
      _who(details) == null
          ? 'Qualcuno sta giocando su questo server'
          : '${_who(details)} sta giocando su questo server',
    ErrorCode.lockLost => 'Il server non risulta più in uso su questo dispositivo',
    ErrorCode.pushIncomplete => 'Salvataggio incompleto',
    ErrorCode.pushExpired => 'Salvataggio scaduto',
    ErrorCode.tooLarge => 'Troppo grande per l\'hub',
    ErrorCode.isHead => 'Non si può fare sulla versione attuale',
    ErrorCode.blobsMissing => 'Mancano dei file sull\'hub: questa versione non è completa',
    ErrorCode.notLocked => 'Il server non è aperto',
    ErrorCode.featureOff => 'Funzione disattivata nelle impostazioni dell\'hub',
    ErrorCode.fromConfig => 'Questo admin è fissato nella configurazione dell\'hub',
    ErrorCode.lastAdmin => 'Serve almeno un admin',
    ErrorCode.badHash => 'File ricevuto danneggiato',
    ErrorCode.rateLimited => 'Troppe richieste: riprova tra qualche secondo',
    ErrorCode.upstream =>
      details['error'] != null
          ? 'Errore del servizio esterno: ${details['error']}'
          : 'Il servizio esterno non risponde',
    ErrorCode.diskFull => 'Il disco dell\'hub è pieno',
    ErrorCode.internal => 'Errore interno dell\'hub',
  };
  @override
  String get offline => 'Hub non raggiungibile. Controlla che ZeroTier sia attivo.';
  @override
  String unexpected(String what) => 'Errore inatteso: $what';
}

final class _En implements ErrorStrings {
  const _En();
  @override
  String api(ErrorCode code, Map<String, Object?> details) => switch (code) {
    ErrorCode.badRequest =>
      details['field'] != null ? 'Invalid value: ${details['field']}' : 'Invalid request',
    ErrorCode.badPath => 'Invalid path: ${_d(details, 'path')}',
    ErrorCode.unauthenticated => 'This device is not on the hub\'s network',
    ErrorCode.forbidden => 'Only an admin can do this',
    ErrorCode.notFound => 'Not found: it may have been deleted',
    ErrorCode.spaceGone => 'This server was deleted',
    ErrorCode.staleBase => 'Another save arrived in the meantime. Reload and retry',
    ErrorCode.massDelete => 'The save would remove too many files',
    ErrorCode.locked =>
      _who(details) == null
          ? 'Someone is playing on this server'
          : '${_who(details)} is playing on this server',
    ErrorCode.lockLost => 'The lock no longer belongs to this device',
    ErrorCode.pushIncomplete => 'Incomplete save',
    ErrorCode.pushExpired => 'Save expired',
    ErrorCode.tooLarge => 'Too large for the hub',
    ErrorCode.isHead => 'Not allowed on the current version',
    ErrorCode.blobsMissing => 'Files are missing on the hub: this version is incomplete',
    ErrorCode.notLocked => 'The server is not open',
    ErrorCode.featureOff => 'Feature turned off in the hub settings',
    ErrorCode.fromConfig => 'This admin is set in the hub configuration',
    ErrorCode.lastAdmin => 'At least one admin is needed',
    ErrorCode.badHash => 'File received damaged',
    ErrorCode.rateLimited => 'Too many requests: retry in a few seconds',
    ErrorCode.upstream =>
      details['error'] != null
          ? 'External service error: ${details['error']}'
          : 'The external service is not responding',
    ErrorCode.diskFull => 'The hub\'s disk is full',
    ErrorCode.internal => 'Internal hub error',
  };
  @override
  String get offline => 'Hub not reachable. Check that ZeroTier is running.';
  @override
  String unexpected(String what) => 'Unexpected error: $what';
}
