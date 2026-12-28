// Abstract HTTP and SSE transport of the web hub: in the browser it is fetch +
// EventSource (browser_transport.dart), in tests an in-memory fake. This way
// decoding and reconnection can be tested on the VM, without a browser.
import 'dart:convert';

/// HTTP response: status and body already read as text.
final class TransportResponse {
  const TransportResponse(this.status, this.body, {this.headers = const {}});

  final int status;
  final String body;

  /// Headers with lowercase names.
  final Map<String, String> headers;
}

/// The request did not reach the hub (network, timeout, hub off).
final class TransportFailure implements Exception {
  const TransportFailure(this.reason);
  final String reason;

  @override
  String toString() => 'TransportFailure: $reason';
}

/// Whether the browser has to finish a request also after the page is closed: an
/// edit saved in that moment. It accepts 64 KiB of these at a time.
bool outlivesPage(String method, String? body) =>
    method == 'PATCH' && utf8.encode(body ?? '').length < 60 * 1024;

/// Receiver of the events of an SSE connection.
abstract interface class EventSourceListener {
  /// The connection is open (also after a browser reconnection).
  void onOpen();

  /// A message: `id:` (null if absent) and `data:`.
  void onMessage(String? id, String data);

  /// Error. [closed]: the browser will not retry by itself (e.g. HTTP error
  /// response); otherwise it is already retrying with `Last-Event-ID`.
  void onError({required bool closed});
}

/// An open SSE connection.
abstract interface class EventSourceConnection {
  void close();
}

/// Transport to the hub.
abstract interface class HubTransport {
  /// A request. [body] is already-encoded JSON. Throws [TransportFailure] if
  /// the hub does not answer.
  Future<TransportResponse> send(
    String method,
    Uri url, {
    Map<String, String> headers = const {},
    String? body,
  });

  /// Opens an SSE stream on [url]. [eventTypes] are the `event:` names to
  /// listen to besides unnamed messages.
  EventSourceConnection openEvents(
    Uri url,
    EventSourceListener listener, {
    List<String> eventTypes = const [],
  });
}
