import 'dart:js_interop';
import 'dart:ui';

import 'package:web/web.dart' as web;

void updateTrainingBrowserTheme(Color color, Brightness brightness) {
  final hex = (color.toARGB32() & 0xffffff).toRadixString(16).padLeft(6, '0');
  final value = '#$hex';
  final root = web.document.documentElement;
  if (root == null ||
      !root.isA<web.HTMLElement>() ||
      root.getAttribute('data-app-theme-color') == value) {
    return;
  }
  root.setAttribute('data-app-theme-color', value);
  final html = root as web.HTMLElement;
  html.style.backgroundColor = value;
  html.style.colorScheme = brightness.name;
  for (final id in ['theme-light', 'theme-dark']) {
    final meta = web.document.getElementById(id);
    if (meta != null && meta.isA<web.HTMLMetaElement>()) {
      (meta as web.HTMLMetaElement).content = value;
    }
  }
}
