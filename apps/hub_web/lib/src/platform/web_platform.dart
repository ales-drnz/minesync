// Browser services used by the app, abstract for the tests: local preferences,
// browser languages, operating system, page address, downloads, external links,
// clipboard and the question before the page closes.
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

abstract class WebPlatform {
  /// Preference saved in the browser (null if absent or if storage is
  /// unavailable, e.g. private browsing).
  String? readPref(String key);

  /// Saves (or with null removes) a preference; errors are ignored.
  void writePref(String key, String? value);

  /// Preferred browser languages (like `Accept-Language`), in order.
  List<String> get languages;

  /// User agent, to recognize the operating system.
  String get userAgent;

  /// Page address (the hub).
  Uri get origin;

  /// Makes the browser download [url].
  void download(Uri url, {String? filename});

  /// While true the browser asks before it closes or reloads the page.
  void askBeforeClosing(bool on);

  /// The Back of the browser.
  void back();

  /// Opens [url] in a new tab.
  void openExternal(Uri url);

  /// Copies to the clipboard.
  Future<void> copy(String text) => Clipboard.setData(ClipboardData(text: text));

  /// Network image (world and mod icons); null = do not load.
  ImageProvider? networkImage(Uri url) => NetworkImage(url.toString());
}
