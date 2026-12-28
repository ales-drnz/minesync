part of '../store.dart';

/// Hub settings: reading them, changing them, telling who applies them.
extension StoreSettings on HubStore {
  /// `GET /settings`.
  HubSettings hubSettings() => HubSettings(
    sections: settings.sections,
    defaults: const SettingsSections(),
    changed: settingsChanged,
  );

  Future<void> _saveSettings(Settings s, SettingsChange? c) => writeJsonAtomic(settingsPath, {
    'sections': s.toJson(),
    if (c != null) 'changed': c.toJson(),
  }, mode: 0x180);

  void _notifySettings() {
    for (final f in settingsListeners.toList()) {
      try {
        f(settings);
      } catch (e, s) {
        _log('hub: applying the settings: $e\n$s');
      }
    }
  }

  /// `PATCH /settings/{section}`: validates everything, saves, applies and
  /// publishes.
  Future<HubSettings> patchSettings(Identity who, String section, Object? body) => _settingsIo.run(
    () async {
      if (!isSettingsSection(section)) {
        throw ApiError(ErrorCode.notFound, 'no such settings section: $section');
      }
      final values = validateSection(section, body);
      final next = settings.withValues(section, values);
      final c = _change(who, section);
      await _saveSettings(next, c);
      settings = next;
      settingsChanged = c;
      events.publish(EventType.settings, actor: who.name, data: settingsEventData(section, values));
      _notifySettings();
      return hubSettings();
    },
  );

  SettingsChange _change(Identity who, String section) =>
      SettingsChange(by: who.name, byId: who.id, at: clock.wallMs(), section: section);

  /// Records a change made elsewhere (Telegram) as «Last change: …».
  /// Publishes no events: whoever made the change does.
  Future<void> noteSettingsChange(Identity who, String section) => _settingsIo.run(() async {
    final c = _change(who, section);
    await _saveSettings(settings, c);
    settingsChanged = c;
  });
}
