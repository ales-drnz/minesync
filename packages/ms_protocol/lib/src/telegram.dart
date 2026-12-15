// Telegram bot: settings and state. The token never leaves the hub: the
// responses only have tokenSet and tokenHint (B-TG-28).
import 'json.dart';
import 'models.dart' show integer, obj, str, strings;

/// Language of the bot's messages: `hub` follows «Admin › General».
const List<String> telegramLanguages = ['hub', 'it', 'en'];

enum TelegramState {
  /// Turned off by the admin.
  disabled,

  /// On but without token or chat: sends nothing.
  incomplete,
  active,

  /// On, but the last send failed.
  error;

  static TelegramState parse(Object? v) => enumOf(values, v, 'bot state');
}

/// What to announce.
final class TelegramNotify {
  const TelegramNotify({
    this.open = true,
    this.close = true,
    this.alerts = true,
    this.status = true,
  });

  factory TelegramNotify.fromJson(Object? j) {
    final m = obj(j, 'notify');
    return TelegramNotify(
      open: boolean(m, 'open'),
      close: boolean(m, 'close'),
      alerts: boolean(m, 'alerts'),
      status: boolean(m, 'status'),
    );
  }

  /// Server open.
  final bool open;

  /// Server closed (also «not responding»).
  final bool close;

  /// No save for too long, disk almost full.
  final bool alerts;

  /// Answers /status (only this way the bot reads updates).
  final bool status;

  Map<String, Object?> toJson() => {
    'open': open,
    'close': close,
    'alerts': alerts,
    'status': status,
  };
}

/// Saved settings, as the hub returns them (without token).
final class TelegramSettings {
  const TelegramSettings({
    this.enabled = false,
    this.tokenSet = false,
    this.tokenHint,
    this.chat,
    this.language = 'hub',
    this.notify = const TelegramNotify(),
    this.coalesceMinutes = 1,
    this.pushWarnMinutes = 30,
    this.topics = const {},
  });

  factory TelegramSettings.fromJson(Object? j) {
    final m = obj(j, 'telegram');
    return TelegramSettings(
      enabled: boolean(m, 'enabled'),
      tokenSet: boolean(m, 'tokenSet'),
      tokenHint: optStr(m, 'tokenHint'),
      chat: optStr(m, 'chat'),
      language: str(m, 'language'),
      notify: TelegramNotify.fromJson(m['notify']),
      coalesceMinutes: integer(m, 'coalesceMinutes'),
      pushWarnMinutes: integer(m, 'pushWarnMinutes'),
      topics: intMap(m, 'topics'),
    );
  }

  final bool enabled;
  final bool tokenSet;

  /// Last 4 characters of the token.
  final String? tokenHint;

  /// `-100…`, digits or `@channel`, as a string.
  final String? chat;
  final String language;
  final TelegramNotify notify;

  /// Closing and reopening the same host within this many minutes = no
  /// message (0–60).
  final int coalesceMinutes;

  /// Alert if an open server has not saved for this many minutes (5–1440).
  final int pushWarnMinutes;

  /// Space id → thread (always > 1). No entry = main chat.
  final Map<String, int> topics;

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'tokenSet': tokenSet,
    if (tokenHint != null) 'tokenHint': tokenHint,
    if (chat != null) 'chat': chat,
    'language': language,
    'notify': notify.toJson(),
    'coalesceMinutes': coalesceMinutes,
    'pushWarnMinutes': pushWarnMinutes,
    'topics': topics,
  };
}

/// `GET /telegram` and response of `PATCH /telegram`.
final class TelegramStatus {
  const TelegramStatus({
    required this.settings,
    required this.state,
    this.chatTitle,
    this.botUsername,
    this.lastSentAt,
    this.lastSent,
    this.lastError,
    this.lastErrorAt,
    this.missingTopics = const [],
  });

  factory TelegramStatus.fromJson(Object? j) {
    final m = obj(j, 'telegram');
    return TelegramStatus(
      settings: TelegramSettings.fromJson(m['settings']),
      state: TelegramState.parse(m['state']),
      chatTitle: optStr(m, 'chatTitle'),
      botUsername: optStr(m, 'botUsername'),
      lastSentAt: optInt(m, 'lastSentAt'),
      lastSent: optStr(m, 'lastSent'),
      lastError: optStr(m, 'lastError'),
      lastErrorAt: optInt(m, 'lastErrorAt'),
      missingTopics: strings(m, 'missingTopics'),
    );
  }

  final TelegramSettings settings;
  final TelegramState state;

  /// Chat title (getChat), if known.
  final String? chatTitle;
  final String? botUsername;

  /// Last message sent: when and its first line.
  final int? lastSentAt;
  final String? lastSent;

  /// Last Telegram error, API text (never the token).
  final String? lastError;
  final int? lastErrorAt;

  /// Spaces whose topic no longer exists (B-TG-21).
  final List<String> missingTopics;

  Map<String, Object?> toJson() => {
    'settings': settings.toJson(),
    'state': state.name,
    if (chatTitle != null) 'chatTitle': chatTitle,
    if (botUsername != null) 'botUsername': botUsername,
    if (lastSentAt != null) 'lastSentAt': lastSentAt,
    if (lastSent != null) 'lastSent': lastSent,
    if (lastError != null) 'lastError': lastError,
    if (lastErrorAt != null) 'lastErrorAt': lastErrorAt,
    if (missingTopics.isNotEmpty) 'missingTopics': missingTopics,
  };
}

/// Body of `PATCH /telegram`: only the fields present change.
final class TelegramPatch {
  const TelegramPatch({
    this.enabled,
    this.token,
    this.removeToken = false,
    this.chat,
    this.language,
    this.notify,
    this.coalesceMinutes,
    this.pushWarnMinutes,
    this.topics,
  });

  final bool? enabled;

  /// New token; null or empty = unchanged.
  final String? token;

  /// Removes the token (rejected if the bot stays on).
  final bool removeToken;
  final String? chat;
  final String? language;
  final TelegramNotify? notify;
  final int? coalesceMinutes;
  final int? pushWarnMinutes;

  /// Space id → thread number or `t.me/…` link (B-TG-26); `""` or `"1"` =
  /// main chat. If present it replaces the whole map.
  final Map<String, String>? topics;

  Map<String, Object?> toJson() => {
    'enabled': ?enabled,
    if (token != null && token!.isNotEmpty) 'token': token,
    if (removeToken) 'removeToken': true,
    'chat': ?chat,
    'language': ?language,
    if (notify != null) 'notify': notify!.toJson(),
    'coalesceMinutes': ?coalesceMinutes,
    'pushWarnMinutes': ?pushWarnMinutes,
    'topics': ?topics,
  };
}

/// Response of `POST /telegram/test`.
final class TelegramTestResult {
  const TelegramTestResult({required this.sentAt, required this.chat, this.thread});

  factory TelegramTestResult.fromJson(Object? j) {
    final m = obj(j, 'test');
    return TelegramTestResult(
      sentAt: integer(m, 'sentAt'),
      chat: str(m, 'chat'),
      thread: optInt(m, 'thread'),
    );
  }

  final int sentAt;
  final String chat;
  final int? thread;

  Map<String, Object?> toJson() => {
    'sentAt': sentAt,
    'chat': chat,
    if (thread != null) 'thread': thread,
  };
}

/// A chat seen in the bot's latest updates («Find chat»).
final class TelegramChat {
  const TelegramChat({required this.id, required this.type, this.title, this.thread});

  factory TelegramChat.fromJson(Object? j) {
    final m = obj(j, 'chat');
    return TelegramChat(
      id: str(m, 'id'),
      type: str(m, 'type'),
      title: optStr(m, 'title'),
      thread: optInt(m, 'thread'),
    );
  }

  /// Id as a string (e.g. `-100…`).
  final String id;

  /// `group`, `supergroup`, `channel`, `private`.
  final String type;
  final String? title;

  /// Thread of the message, if written in a topic.
  final int? thread;

  Map<String, Object?> toJson() => {
    'id': id,
    'type': type,
    if (title != null) 'title': title,
    if (thread != null) 'thread': thread,
  };
}
