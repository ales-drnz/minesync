// Texts of a server's Administration tab (admin only): identity, own or
// inherited values, exclusions, disk and cleanup, deletion. Different from the
// hub's Admin area (admin_strings.dart).
import 'package:ms_l10n/ms_l10n.dart';

abstract final class ServerAdminStrings {
  static ServerAdminStrings of(Lang l) => switch (l) {
    Lang.it => const _It(),
    Lang.en => const _En(),
  };

  // identity
  String get identityTitle;
  String get name;
  String get nameHint;
  String get nameRequired;
  String get rename;
  String renamed(String name);
  String get idLabel;
  String get profile;
  String get profileHint;

  // values for this server
  String get overridesTitle;
  String get overridesNote;
  String get overridesSaved;
  String get inherit;
  String get customize;
  String originOf(String what);
  String globalIs(String v);
  String get notANumber;
  String fieldLabel(String k);
  String get autosave;
  String minutes(int n);
  String get minutesUnit;
  String get autostop;
  String autostopOn(int n);
  String get autostopSwitch;
  String get autostopUnit;
  String get crashRestarts;
  String get portTest;
  String get portTestSwitch;
  String get on;
  String get off;
  String get retention;
  String retentionValue(int last, int hours, int days);
  String get keepLastUnit;
  String get keepHoursUnit;
  String get keepDaysUnit;
  String get protection;
  String protectionValue(int pct, int min);
  String get ratioUnit;
  String get minFilesUnit;

  // exclusions
  String get exclusionsTitle;
  String moreFromProfile(int n);
  String removePattern(String p);
  String get newPattern;
  String get patternPlaceholder;
  String get add;
  String get alreadyThere;
  String patternAdded(String p);
  String patternRemoved(String p);

  // disk and cleanup
  String get diskTitle;
  String get usagePending;

  // deletion
  String get dangerTitle;
  String deleteText(String server, int? gens, String? size);
  String deleteButton(String server);
  String deleteTitle(String server);
  String deleteBody(String server);
  String get deleteHelp;
  String deleteConfirm(String server);
  String deleted(String server);
  String get blockedTitle;
  String blockedText(String who, String since);

  String get icon;
  String get iconHint;
  String get idHint;
  String fromHub(String v);
  String get systemPatterns;
  String profilePatterns(String profile);
  String ownPatterns(String server);
  String used(String size);
  String shareOfHub(String pct, String total);
  String total(String size);
}

final class _It implements ServerAdminStrings {
  const _It();
  @override
  String get identityTitle => 'Identità';
  @override
  String get name => 'Nome';
  @override
  String get nameHint => "L'indirizzo fisso non cambia: usa l'id del server.";
  @override
  String get nameRequired => 'Scrivi un nome';
  @override
  String get rename => 'Rinomina';
  @override
  String renamed(String name) => 'Nome cambiato in $name';
  @override
  String get idLabel => 'ID';
  @override
  String get profile => 'Profilo';
  @override
  String get profileHint =>
      'Scelto alla creazione. Determina il profilo da cui vengono ereditate le esclusioni.';
  @override
  String get overridesTitle => 'Valori per questo server';
  @override
  String get overridesNote => 'Le sessioni aperte li applicano dal prossimo salvataggio.';
  @override
  String get overridesSaved => 'Salvato e attivo';
  @override
  String get inherit => 'Eredita';
  @override
  String get customize => 'Personalizza';
  @override
  String originOf(String what) => '$what: origine';
  @override
  String globalIs(String v) => "Sull'hub: $v";
  @override
  String get notANumber => 'Inserisci un numero intero';
  @override
  String fieldLabel(String k) => switch (k) {
    'autosaveMinutes' => 'Minuti tra un salvataggio e l\'altro',
    'autostopMinutes' => 'Minuti senza giocatori',
    'crashRestarts' => 'Riavvii dopo un crash',
    'keepLast' => 'Ultime versioni',
    'keepHours' => 'Ore in cui tenerle tutte',
    'keepDays' => 'Giorni con una al giorno',
    'massDeleteRatio' => 'Percentuale di file tolti',
    _ => 'File minimi',
  };
  @override
  String get autosave => 'Salvataggio automatico';
  @override
  String minutes(int n) => 'ogni $n min';
  @override
  String get minutesUnit => 'minuti';
  @override
  String get autostop => 'Arresto se vuoto';
  @override
  String autostopOn(int n) => 'attivo, $n min';
  @override
  String get autostopSwitch => 'Arresta il server senza giocatori';
  @override
  String get autostopUnit => 'minuti senza giocatori';
  @override
  String get crashRestarts => 'Riavvii dopo un crash';
  @override
  String get portTest => 'Verifica della porta';
  @override
  String get portTestSwitch => "L'hub verifica la porta di chi ospita";
  @override
  String get on => 'attiva';
  @override
  String get off => 'disattivata';
  @override
  String get retention => 'Conservazione della storia';
  @override
  String retentionValue(int last, int hours, int days) => 'ultime $last, $hours h, $days giorni';
  @override
  String get keepLastUnit => 'ultime versioni';
  @override
  String get keepHoursUnit => 'ore, tutte le versioni';
  @override
  String get keepDaysUnit => 'giorni, una al giorno';
  @override
  String get protection => 'Protezione dalle cancellazioni';
  @override
  String protectionValue(int pct, int min) => 'oltre il $pct % dei file, con almeno $min file';
  @override
  String get ratioUnit => '% dei file al massimo';
  @override
  String get minFilesUnit => 'file almeno';
  @override
  String get exclusionsTitle => 'Esclusioni';
  @override
  String moreFromProfile(int n) => n == 1 ? 'Mostra un\'altra' : 'Mostra altre $n';
  @override
  String removePattern(String p) => 'Rimuovi $p';
  @override
  String get newPattern => 'Nuovo pattern';
  @override
  String get patternPlaceholder => 'es. bluemap/ oppure *.bak';
  @override
  String get add => 'Aggiungi';
  @override
  String get alreadyThere => 'Pattern già presente';
  @override
  String patternAdded(String p) => '$p escluso';
  @override
  String patternRemoved(String p) => '$p di nuovo sincronizzato';
  @override
  String get diskTitle => 'Disco e pulizia';
  @override
  String get usagePending => "Calcolo dello spazio occupato in corso.";
  @override
  String get dangerTitle => 'Zona pericolosa';
  @override
  String deleteText(String server, int? gens, String? size) =>
      "Elimina $server dall'hub${switch (gens) {
        null => '',
        1 => ' con la sua unica versione',
        _ => ' con tutte le $gens versioni',
      }}${size == null ? '' : ' ($size)'}. Le copie sui PC dei giocatori restano. Operazione irreversibile.";
  @override
  String deleteButton(String server) => 'Elimina $server…';
  @override
  String deleteTitle(String server) => 'Eliminare $server?';
  @override
  String deleteBody(String server) =>
      "$server viene eliminato dall'hub con tutta la sua storia. Le copie sui PC dei giocatori restano.";
  @override
  String get deleteHelp => 'Il pulsante si attiva quando il nome corrisponde.';
  @override
  String deleteConfirm(String server) => 'Elimina $server';
  @override
  String deleted(String server) => '$server eliminato';
  @override
  String get blockedTitle => 'Non disponibile durante una partita';
  @override
  String blockedText(String who, String since) =>
      '$who ospita il server da $since. Attendi la chiusura o forza il rilascio dalla Panoramica.';
  @override
  String get icon => 'Icona';
  @override
  String get iconHint => 'Dal file server-icon.png nella cartella del server.';
  @override
  String get idHint => 'Non cambia.';
  @override
  String fromHub(String v) => "Dall'hub: $v";
  @override
  String get systemPatterns => 'Di sistema';
  @override
  String profilePatterns(String profile) =>
      'Dal profilo $profile, si cambiano in Admin, Esclusioni';
  @override
  String ownPatterns(String server) => 'Solo per $server';
  @override
  String used(String size) => '$size effettivamente occupati';
  @override
  String shareOfHub(String pct, String total) => "$pct dello spazio dell'hub ($total)";
  @override
  String total(String size) => '$size in totale';
}

final class _En implements ServerAdminStrings {
  const _En();
  @override
  String get identityTitle => 'Identity';
  @override
  String get name => 'Name';
  @override
  String get nameHint => "The fixed address does not change: it uses the server's id.";
  @override
  String get nameRequired => 'Type a name';
  @override
  String get rename => 'Rename';
  @override
  String renamed(String name) => 'Renamed to $name';
  @override
  String get idLabel => 'ID';
  @override
  String get profile => 'Profile';
  @override
  String get profileHint =>
      'Chosen at creation. Determines the profile the exclusions are inherited from.';
  @override
  String get overridesTitle => 'Values for this server';
  @override
  String get overridesNote => 'Open sessions apply them from the next save.';
  @override
  String get overridesSaved => 'Saved and active';
  @override
  String get inherit => 'Inherit';
  @override
  String get customize => 'Customise';
  @override
  String originOf(String what) => '$what: source';
  @override
  String globalIs(String v) => 'On the hub: $v';
  @override
  String get notANumber => 'Enter a whole number';
  @override
  String fieldLabel(String k) => switch (k) {
    'autosaveMinutes' => 'Minutes between saves',
    'autostopMinutes' => 'Minutes without players',
    'crashRestarts' => 'Restarts after a crash',
    'keepLast' => 'Last versions',
    'keepHours' => 'Hours keeping all',
    'keepDays' => 'Days with one a day',
    'massDeleteRatio' => 'Percentage of files removed',
    _ => 'Minimum files',
  };
  @override
  String get autosave => 'Autosave';
  @override
  String minutes(int n) => 'every $n min';
  @override
  String get minutesUnit => 'minutes';
  @override
  String get autostop => 'Stop when empty';
  @override
  String autostopOn(int n) => 'on, $n min';
  @override
  String get autostopSwitch => 'Stop the server without players';
  @override
  String get autostopUnit => 'minutes without players';
  @override
  String get crashRestarts => 'Restarts after a crash';
  @override
  String get portTest => 'Port test';
  @override
  String get portTestSwitch => 'The hub tests the host port';
  @override
  String get on => 'on';
  @override
  String get off => 'off';
  @override
  String get retention => 'History retention';
  @override
  String retentionValue(int last, int hours, int days) => 'last $last, $hours h, $days days';
  @override
  String get keepLastUnit => 'last versions';
  @override
  String get keepHoursUnit => 'hours, all of them';
  @override
  String get keepDaysUnit => 'days, one a day';
  @override
  String get protection => 'Mass delete protection';
  @override
  String protectionValue(int pct, int min) => 'over $pct % of the files, with at least $min files';
  @override
  String get ratioUnit => '% of the files at most';
  @override
  String get minFilesUnit => 'files at least';
  @override
  String get exclusionsTitle => 'Exclusions';
  @override
  String moreFromProfile(int n) => 'Show $n more';
  @override
  String removePattern(String p) => 'Remove $p';
  @override
  String get newPattern => 'New pattern';
  @override
  String get patternPlaceholder => 'e.g. bluemap/ or *.bak';
  @override
  String get add => 'Add';
  @override
  String get alreadyThere => 'Pattern already present';
  @override
  String patternAdded(String p) => '$p excluded';
  @override
  String patternRemoved(String p) => '$p synced again';
  @override
  String get diskTitle => 'Disk and cleanup';
  @override
  String get usagePending => 'Calculating the space used.';
  @override
  String get dangerTitle => 'Danger zone';
  @override
  String deleteText(String server, int? gens, String? size) =>
      'Deletes $server from the hub${switch (gens) {
        null => '',
        1 => ' with its only version',
        _ => ' with all its $gens versions',
      }}${size == null ? '' : ' ($size)'}. Copies on the players\' PCs are kept. This cannot be undone.';
  @override
  String deleteButton(String server) => 'Delete $server…';
  @override
  String deleteTitle(String server) => 'Delete $server?';
  @override
  String deleteBody(String server) =>
      '$server is deleted from the hub with all its history. Copies on the players\' PCs are kept.';
  @override
  String get deleteHelp => 'The button is enabled when the name matches.';
  @override
  String deleteConfirm(String server) => 'Delete $server';
  @override
  String deleted(String server) => '$server deleted';
  @override
  String get blockedTitle => 'Not available during a game';
  @override
  String blockedText(String who, String since) =>
      '$who has been hosting the server for $since. Wait for it to close or force the release from the Overview.';
  @override
  String get icon => 'Icon';
  @override
  String get iconHint => "From server-icon.png in the server's folder.";
  @override
  String get idHint => 'It never changes.';
  @override
  String fromHub(String v) => 'From the hub: $v';
  @override
  String get systemPatterns => 'System';
  @override
  String profilePatterns(String profile) =>
      'From the $profile profile, changed in Admin, Exclusions';
  @override
  String ownPatterns(String server) => 'Only for $server';
  @override
  String used(String size) => '$size actually used';
  @override
  String shareOfHub(String pct, String total) => "$pct of the hub's space ($total)";
  @override
  String total(String size) => '$size in total';
}
