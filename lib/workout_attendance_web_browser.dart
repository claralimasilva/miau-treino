import 'dart:convert';
import 'dart:js_interop';

import 'package:web/web.dart' as web;

@JS('miauAttendanceDecisions')
external JSPromise<JSString> _decisions();

@JS('miauCorrectAttendance')
external JSPromise<JSAny?> _correct(String day);

@JS('miauClearAttendance')
external JSPromise<JSAny?> _clear();

Future<Map<String, dynamic>> webAttendanceDecisions() async =>
    jsonDecode((await _decisions().toDart).toDart) as Map<String, dynamic>;

Future<void> correctWebAttendance(String day) async {
  await _correct(day).toDart;
}

Future<void> clearWebAttendance() async {
  await _clear().toDart;
}

void Function() listenForWebAttendance(void Function() refresh) {
  final listener = ((web.Event _) => refresh()).toJS;
  web.window.addEventListener('miau-attendance-changed', listener);
  return () =>
      web.window.removeEventListener('miau-attendance-changed', listener);
}
