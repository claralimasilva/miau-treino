import 'dart:typed_data';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:image_picker/image_picker.dart';

import 'gymiau_media_stub.dart'
    if (dart.library.js_interop) 'gymiau_media_web.dart';

/// Inspect bytes, not the filename: iOS may transcode a selected photo.
bool isGymiauHeic(Uint8List bytes) {
  if (bytes.length < 16 ||
      String.fromCharCodes(bytes.sublist(4, 8)) != 'ftyp') {
    return false;
  }
  const brands = {
    'heic',
    'heix',
    'hevc',
    'hevx',
    'heim',
    'heis',
    'mif1',
    'msf1',
  };
  final length = ByteData.sublistView(bytes).getUint32(0);
  final end = length < bytes.length ? length : bytes.length;
  for (var offset = 8; offset + 4 <= end && offset < 256; offset += 4) {
    if (offset == 12) continue;
    if (brands.contains(
      String.fromCharCodes(bytes.sublist(offset, offset + 4)),
    )) {
      return true;
    }
  }
  return false;
}

Future<XFile?> pickGymiauMedia({
  required bool camera,
  required double maxSide,
  bool front = false,
}) => camera
    ? ImagePicker().pickImage(
        source: ImageSource.camera,
        preferredCameraDevice: front ? CameraDevice.front : CameraDevice.rear,
        maxWidth: kIsWeb ? null : maxSide,
        maxHeight: kIsWeb ? null : maxSide,
        imageQuality: kIsWeb ? null : 92,
      )
    : openFile(
        acceptedTypeGroups: [
          const XTypeGroup(
            label: 'Fotos',
            extensions: [
              'jpg',
              'jpeg',
              'png',
              if (kIsWeb) ...['heic', 'heif'],
            ],
            mimeTypes: [
              'image/jpeg',
              'image/png',
              if (kIsWeb) ...['image/heic', 'image/heif'],
            ],
          ),
        ],
      );

Future<Uint8List> readGymiauMedia(
  XFile file, {
  required int maxBytes,
  required int maxPixels,
  required int maxSide,
}) async {
  if (await file.length() > maxBytes) {
    throw const FormatException('Foto muito grande.');
  }
  final bytes = await file.readAsBytes();
  if (bytes.isEmpty || bytes.length > maxBytes) {
    throw const FormatException('Foto vazia ou muito grande.');
  }
  if (!kIsWeb || !isGymiauHeic(bytes)) return bytes;
  try {
    final converted = await convertBrowserHeic(bytes, maxPixels, maxSide);
    if (converted.isEmpty || converted.length > maxBytes) {
      throw const FormatException('Foto muito grande.');
    }
    return converted;
  } catch (_) {
    throw const FormatException(
      'O navegador não conseguiu abrir esta foto HEIC. Escolha uma cópia JPG ou PNG.',
    );
  }
}
