// Telegram Bot API calls. The transport is an interface so tests use a fake
// in-memory Telegram, with no network. The token appears only in the request
// URL and never ends up in an error or a log.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

/// Raw API response: HTTP status and decoded JSON body.
typedef TgReply = ({int status, Object? body});

/// Transport to the Bot API.
abstract interface class TelegramTransport {
  /// Calls `bot<token>/<method>` with [body] as JSON. Throws on network
  /// errors (the message may contain the URL: [TelegramApi] cleans it).
  Future<TgReply> call(String token, String method, Map<String, Object?> body, Duration timeout);

  void close();
}

/// Real transport on dart:io.
final class HttpTelegramTransport implements TelegramTransport {
  HttpTelegramTransport({this.base = 'https://api.telegram.org'});

  final String base;
  final _client = HttpClient()..connectionTimeout = const Duration(seconds: 10);

  @override
  Future<TgReply> call(
    String token,
    String method,
    Map<String, Object?> body,
    Duration timeout,
  ) async {
    Future<TgReply> run() async {
      final req = await _client.postUrl(Uri.parse('$base/bot$token/$method'));
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      final bytes = <int>[];
      await for (final c in res) {
        bytes.addAll(c);
        if (bytes.length > 4 << 20) throw const FormatException('response too large');
      }
      Object? j;
      try {
        j = jsonDecode(utf8.decode(bytes));
      } on FormatException {
        j = null;
      }
      return (status: res.statusCode, body: j);
    }

    return run().timeout(timeout);
  }

  @override
  void close() => _client.close(force: true);
}

/// Telegram or network error, already free of the token.
final class TelegramError implements Exception {
  const TelegramError(
    this.message, {
    this.status,
    this.retryable = false,
    this.retryAfter,
    this.threadNotFound = false,
  });

  /// The API text as is (`Bad Request: chat not found`), or the cleaned
  /// network error.
  final String message;

  /// HTTP status; null for network errors.
  final int? status;

  /// Worth retrying (network, 5xx, 429); not for a wrong token or chat.
  final bool retryable;

  /// `parameters.retry_after` of a 429 response.
  final Duration? retryAfter;

  /// The topic (message_thread_id) no longer exists.
  final bool threadNotFound;

  @override
  String toString() => message;
}

/// Removes [token] from a text (network errors may contain the URL).
String redactToken(String s, String token) {
  var out = s;
  if (token.isNotEmpty) out = out.replaceAll(token, '<token>');
  // for safety also any other .../bot<id>:<secret>/...
  return out.replaceAll(RegExp(r'bot\d+:[A-Za-z0-9_-]+'), 'bot<token>');
}

/// The Bot API calls the hub uses.
final class TelegramApi {
  TelegramApi(this.transport);

  final TelegramTransport transport;

  Future<Object?> _call(
    String token,
    String method,
    Map<String, Object?> body, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final TgReply r;
    try {
      r = await transport.call(token, method, body, timeout);
    } on TimeoutException {
      throw const TelegramError('network error: timed out', retryable: true);
    } catch (e) {
      throw TelegramError('network error: ${redactToken('$e', token)}', retryable: true);
    }
    final m = r.body is Map<String, Object?>
        ? r.body! as Map<String, Object?>
        : const <String, Object?>{};
    if (r.status == 200 && m['ok'] == true) return m['result'];
    final desc = m['description'] is String ? (m['description']! as String).trim() : '';
    final params = m['parameters'];
    Duration? after;
    if (params is Map<String, Object?> && params['retry_after'] is int) {
      final s = params['retry_after']! as int;
      if (s > 0) after = Duration(seconds: s > 3600 ? 3600 : s);
    }
    final status = r.status == 200 ? 400 : r.status;
    throw TelegramError(
      redactToken(desc.isEmpty ? 'HTTP $status' : desc, token),
      status: status,
      retryable: status >= 500 || status == 429,
      retryAfter: after,
      threadNotFound: desc.toLowerCase().contains('thread not found'),
    );
  }

  /// Sends an HTML message. [thread] > 1: into the forum group's topic (1 is
  /// the General topic and Telegram rejects it: it is never sent).
  Future<void> sendMessage(String token, String chat, String text, {int? thread}) =>
      _call(token, 'sendMessage', {
        'chat_id': chat,
        'text': text,
        'parse_mode': 'HTML',
        'link_preview_options': {'is_disabled': true},
        if (thread != null && thread > 1) 'message_thread_id': thread,
      });

  /// Updates by long polling for [timeoutSec] seconds.
  Future<List<Map<String, Object?>>> getUpdates(
    String token, {
    int? offset,
    int timeoutSec = 0,
  }) async {
    final r = await _call(token, 'getUpdates', {
      'offset': ?offset,
      'timeout': timeoutSec,
      'allowed_updates': ['message'],
    }, timeout: Duration(seconds: timeoutSec + 15));
    return [
      if (r is List<Object?>)
        for (final u in r)
          if (u is Map<String, Object?>) u,
    ];
  }

  /// The bot's username (`getMe`).
  Future<String?> username(String token) async {
    final r = await _call(token, 'getMe', const {});
    return r is Map<String, Object?> && r['username'] is String ? r['username']! as String : null;
  }

  /// The chat title (`getChat`).
  Future<String?> chatTitle(String token, String chat) async {
    final r = await _call(token, 'getChat', {'chat_id': chat});
    if (r is! Map<String, Object?>) return null;
    final t = r['title'] ?? r['username'] ?? r['first_name'];
    return t is String ? t : null;
  }
}
