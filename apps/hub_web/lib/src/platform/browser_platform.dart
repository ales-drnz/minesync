// Browser WebPlatform (package:web). Web only.
import 'dart:js_interop';

import 'package:web/web.dart' as web;

import 'web_platform.dart';

final class BrowserPlatform extends WebPlatform {
  @override
  String? readPref(String key) {
    try {
      return web.window.localStorage.getItem(key);
    } on Object {
      return null; // storage blocked or absent
    }
  }

  @override
  void writePref(String key, String? value) {
    try {
      if (value == null) {
        web.window.localStorage.removeItem(key);
      } else {
        web.window.localStorage.setItem(key, value);
      }
    } on Object {
      // quota full or storage blocked: the preference only holds for this visit
    }
  }

  @override
  List<String> get languages {
    try {
      final l = web.window.navigator.languages.toDart.map((s) => s.toDart).toList();
      return l.isEmpty ? [web.window.navigator.language] : l;
    } on Object {
      return const [];
    }
  }

  @override
  String get userAgent => web.window.navigator.userAgent;

  @override
  Uri get origin => Uri.parse(web.window.location.origin);

  @override
  void download(Uri url, {String? filename}) {
    final a = web.HTMLAnchorElement()
      ..href = url.toString()
      ..download = filename ?? '';
    web.document.body?.append(a);
    a.click();
    a.remove();
  }

  // the same object for both calls: the browser compares it
  static final _ask = ((web.Event e) => e.preventDefault()).toJS;

  @override
  void askBeforeClosing(bool on) => on
      ? web.window.addEventListener('beforeunload', _ask)
      : web.window.removeEventListener('beforeunload', _ask);

  @override
  void back() => web.window.history.back();

  @override
  void openExternal(Uri url) {
    web.window.open(url.toString(), '_blank', 'noopener,noreferrer');
  }
}
