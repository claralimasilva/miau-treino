import 'dart:async';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

class WorkoutScreenAwakePlatform {
  WorkoutScreenAwakePlatform() {
    _visibility = ((web.Event _) => _reconcile()).toJS;
    _hide = ((web.Event _) {
      _pageHidden = true;
      _reconcile();
    }).toJS;
    _show = ((web.Event _) {
      _pageHidden = false;
      _reconcile();
    }).toJS;
    web.document.addEventListener('visibilitychange', _visibility);
    web.window.addEventListener('pagehide', _hide);
    web.window.addEventListener('pageshow', _show);
  }

  late final JSFunction _visibility, _hide, _show;
  bool _active = false;
  bool _disposed = false;
  bool _pageHidden = false;
  bool _requesting = false;
  int _revision = 0;
  web.WakeLockSentinel? _sentinel;

  bool get _want =>
      _active &&
      !_disposed &&
      !_pageHidden &&
      web.document.visibilityState == 'visible';

  void setActive(bool value) {
    if (_disposed || _active == value) return;
    _active = value;
    _reconcile();
  }

  void _reconcile() {
    if (!_want) {
      _revision++;
      final sentinel = _sentinel;
      _sentinel = null;
      if (sentinel != null) unawaited(_release(sentinel));
      return;
    }
    if (_requesting || (_sentinel != null && !_sentinel!.released)) return;
    unawaited(_acquire());
  }

  Future<void> _acquire() async {
    _requesting = true;
    final revision = _revision;
    try {
      final sentinel = await web.window.navigator.wakeLock
          .request('screen')
          .toDart;
      if (!_want || revision != _revision) {
        await _release(sentinel);
      } else {
        _sentinel = sentinel;
      }
    } catch (_) {
      // Unsupported browsers, permission or low battery: use ordinary
      // screen timeout. No video/audio fallback or repeated requests.
    } finally {
      _requesting = false;
      if (_want && revision != _revision) _reconcile();
    }
  }

  Future<void> _release(web.WakeLockSentinel sentinel) async {
    try {
      if (!sentinel.released) await sentinel.release().toDart;
    } catch (_) {
      // The browser may already have released the lock.
    }
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    web.document.removeEventListener('visibilitychange', _visibility);
    web.window.removeEventListener('pagehide', _hide);
    web.window.removeEventListener('pageshow', _show);
    _reconcile();
  }
}
