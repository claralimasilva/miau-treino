import 'dart:convert';
import 'dart:js_interop';

@JS('miauTakeGymiauNotice')
external JSPromise<JSString> _take();
@JS('miauSetGymiauNoticeListener')
external void _listen(JSFunction? listener);

Future<Map<String, dynamic>?> takeWebGymiauNotice() async {
  try {
    final result = jsonDecode(
      (await _take().toDart.timeout(const Duration(seconds: 5))).toDart,
    );
    return result is Map<String, dynamic> ? result : null;
  } catch (_) {
    return null;
  }
}

void setWebGymiauNoticeListener(void Function()? callback) {
  try {
    _listen(callback == null ? null : callback.toJS);
  } catch (_) {
    // Old service worker remains supported.
  }
}
