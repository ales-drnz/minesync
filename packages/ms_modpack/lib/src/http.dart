// Abstract HTTP transport: the models and the Modrinth client stay pure Dart
// (web too); lib/io.dart provides the dart:io implementation, tests a fake.
// Never real network in tests.
import 'dart:async';
import 'dart:typed_data';

/// A request.
final class HttpReq {
  const HttpReq(this.method, this.url, {this.headers = const {}, this.body});

  final String method;
  final Uri url;
  final Map<String, String> headers;
  final List<int>? body;

  @override
  String toString() => '$method $url';
}

/// A response with the body streamed.
final class HttpRes {
  HttpRes(this.status, Map<String, String> headers, this.body, {this.contentLength})
    : headers = {for (final e in headers.entries) e.key.toLowerCase(): e.value};

  /// Response with the body already in memory (for test fakes).
  factory HttpRes.bytes(int status, List<int> body, {Map<String, String> headers = const {}}) =>
      HttpRes(status, headers, Stream.value(body), contentLength: body.length);

  final int status;

  /// Headers with lowercase names.
  final Map<String, String> headers;
  final Stream<List<int>> body;

  /// Declared length, if known.
  final int? contentLength;

  bool get ok => status >= 200 && status < 300;

  /// The whole body, at most [max] bytes ([HttpBodyTooLarge] beyond).
  Future<Uint8List> readAll({int max = 64 << 20}) async {
    final b = BytesBuilder(copy: false);
    await for (final c in body) {
      b.add(c);
      if (b.length > max) throw HttpBodyTooLarge(max);
    }
    return b.takeBytes();
  }

  /// Discards the body.
  Future<void> drain() => body.drain<void>().catchError((Object _) {});
}

/// Body larger than the cap.
final class HttpBodyTooLarge implements Exception {
  const HttpBodyTooLarge(this.max);
  final int max;
  @override
  String toString() => 'HttpBodyTooLarge($max)';
}

/// Network error (connection refused, DNS, timeout): the service does not
/// respond.
final class HttpUnavailable implements Exception {
  const HttpUnavailable(this.url, this.cause);
  final Uri url;
  final Object cause;
  @override
  String toString() => 'HttpUnavailable($url): $cause';
}

/// The transport. Throws [HttpUnavailable] if there is no response.
abstract interface class HttpTransport {
  Future<HttpRes> send(HttpReq req);
}
