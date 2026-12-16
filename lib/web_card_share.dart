import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import 'browser_download.dart';

/// Render the PNG before this dialog. The second explicit tap restores
/// transient user activation required by Safari's native share sheet.
Future<void> showPreparedWebCard(
  BuildContext context,
  Uint8List bytes, {
  required String filename,
  required String text,
}) async {
  if (!context.mounted) return;
  await showDialog<void>(
    context: context,
    builder: (_) => _PreparedCard(bytes: bytes, filename: filename, text: text),
  );
}

class _PreparedCard extends StatefulWidget {
  const _PreparedCard({
    required this.bytes,
    required this.filename,
    required this.text,
  });

  final Uint8List bytes;
  final String filename;
  final String text;

  @override
  State<_PreparedCard> createState() => _PreparedCardState();
}

class _PreparedCardState extends State<_PreparedCard> {
  bool _busy = false;
  String? _message;

  Future<void> _share() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(widget.bytes, mimeType: 'image/png')],
          fileNameOverrides: [widget.filename],
          text: widget.text,
          downloadFallbackEnabled: false,
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(
          () => _message =
              'O navegador não abriu o compartilhamento. Use Salvar PNG.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _save() {
    try {
      downloadBrowserFile(widget.bytes, widget.filename, 'image/png');
      setState(
        () => _message =
            'Download solicitado. Confira os Arquivos do dispositivo.',
      );
    } catch (_) {
      setState(() => _message = 'Não foi possível solicitar o download.');
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: const Text('Card pronto'),
    scrollable: true,
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220),
          child: Image.memory(widget.bytes, fit: BoxFit.contain),
        ),
        const SizedBox(height: 12),
        const Text('Compartilhe ou salve a imagem para enviar depois.'),
        if (_message != null) Text(_message!),
      ],
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: const Text('Fechar'),
      ),
      OutlinedButton.icon(
        onPressed: _busy ? null : _save,
        icon: const Icon(Icons.download_rounded),
        label: const Text('Salvar PNG'),
      ),
      FilledButton.icon(
        onPressed: _busy ? null : _share,
        icon: const Icon(Icons.ios_share_rounded),
        label: const Text('Compartilhar'),
      ),
    ],
  );
}
