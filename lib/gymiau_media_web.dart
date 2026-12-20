import 'dart:js_interop';
import 'dart:typed_data';

@JS('miauConvertHeic')
external JSPromise<JSUint8Array> _convert(
  JSUint8Array bytes,
  int maxPixels,
  int maxSide,
);

Future<Uint8List> convertBrowserHeic(
  Uint8List bytes,
  int maxPixels,
  int maxSide,
) async => (await _convert(bytes.toJS, maxPixels, maxSide).toDart).toDart;
