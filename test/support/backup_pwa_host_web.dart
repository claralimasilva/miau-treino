import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// The Flutter test host does not load web/pwa-register.js.
void Function() installBackupPwaHost() {
  final bindings = <String, JSFunction>{
    'miauUpdateAvailable': (() => false.toJS).toJS,
    'miauUpdateMessage': (() => ''.toJS).toJS,
    'miauIsInstalled': (() => true.toJS).toJS,
  };
  final previous = <String, JSAny?>{
    for (final key in bindings.keys) key: globalContext[key],
  };
  for (final entry in bindings.entries) {
    globalContext[entry.key] = entry.value;
  }
  return () {
    for (final entry in previous.entries) {
      globalContext[entry.key] = entry.value;
    }
  };
}
