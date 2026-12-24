import 'dart:js_interop';

import 'package:web/web.dart' as web;

bool get webRestVisible => web.document.visibilityState == 'visible';

/// Safari can restore a suspended page without a new Flutter frame.
class WebRestLifecycle {
  WebRestLifecycle(void Function() onVisibilityChanged) {
    _listener = ((web.Event event) {
      onVisibilityChanged();
    }).toJS;
    web.document.addEventListener('visibilitychange', _listener);
    web.window.addEventListener('pageshow', _listener);
  }

  late final JSFunction _listener;

  void dispose() {
    web.document.removeEventListener('visibilitychange', _listener);
    web.window.removeEventListener('pageshow', _listener);
  }
}

// Reuse the same element when the user tests the sound and when rest ends.
// Safari may still reject playback after suspension; the visual alert remains.
web.HTMLAudioElement? _audio;

Future<bool> playWebRestSound() async {
  if (!webRestVisible) return false;
  try {
    final audio = _audio ??=
        (web.document.createElement('audio') as web.HTMLAudioElement)
          ..src = Uri.parse(web.document.baseURI)
              .resolve('assets/android/app/src/main/res/raw/miau_alerta.wav')
              .toString()
          ..preload = 'auto';
    audio.currentTime = 0;
    await audio.play().toDart;
    return true;
  } catch (_) {
    return false;
  }
}
