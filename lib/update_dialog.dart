// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_settings.dart';

Future<void> showUpdateDialog(
  BuildContext context,
  AppSettings settings,
  Map<String, dynamic> release, {
  bool startDownload = false,
}) async {
  if (ModalRoute.of(context)?.isCurrent == false) return;
  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _UpdateDialog(
      settings: settings,
      release: release,
      startDownload: startDownload,
    ),
  );
}

Future<void> openOfficialReleasePage(
  BuildContext context,
  AppSettings settings,
) async {
  try {
    await settings.openReleasePage();
  } catch (_) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Não foi possível abrir o navegador.')),
      );
    }
  }
}

class _UpdateDialog extends StatefulWidget {
  const _UpdateDialog({
    required this.settings,
    required this.release,
    required this.startDownload,
  });

  final bool startDownload;
  final AppSettings settings;
  final Map<String, dynamic> release;

  @override
  State<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends State<_UpdateDialog> {
  bool _busy = false;
  bool _dismissed = false;
  double? _progress;
  int? _readyId;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.startDownload) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !_busy) _update();
      });
    }
  }

  Future<void> _update() async {
    setState(() {
      _busy = true;
      _error = null;
      _progress = null;
    });
    try {
      if (_readyId == null) {
        final id = await widget.settings.startUpdateDownload(
          widget.release['downloadUrl'] as String,
        );
        while (mounted && !_dismissed) {
          final snapshot = await widget.settings.updateDownloadStatus(id);
          if (!mounted || _dismissed) return;
          switch (snapshot['status']) {
            case 'complete':
              _readyId = id;
            case 'failed':
              throw PlatformException(code: 'download_failed');
          }
          if (_readyId != null) break;
          final received = snapshot['received'] as num? ?? 0;
          final total = snapshot['total'] as num? ?? 0;
          setState(() {
            _progress = total > 0 ? (received / total).clamp(0.0, 1.0) : null;
          });
          await Future<void>.delayed(const Duration(milliseconds: 500));
        }
      }
      if (!mounted || _dismissed) return;
      await widget.settings.installUpdate(_readyId!);
      if (mounted && !_dismissed && ModalRoute.of(context)?.isCurrent == true) {
        setState(() => _busy = false);
        Navigator.pop(context);
      }
    } on PlatformException catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        if (const {
          'missing_download',
          'checksum_mismatch',
          'checksum_unavailable',
        }.contains(error.code)) {
          _readyId = null;
        }
        _error = switch (error.code) {
          'checksum_mismatch' =>
            'O arquivo baixado não passou na verificação de integridade. Baixe novamente.',
          'checksum_unavailable' =>
            'Não foi possível verificar a integridade da atualização. Confira a conexão e tente novamente.',
          'install_permission' =>
            'Permita que o Miau Treino instale apps e tente instalar novamente.',
          'install_failed' =>
            'Não foi possível abrir o instalador. Tente novamente.',
          _ =>
            'Não foi possível baixar a atualização. Confira a conexão e tente novamente.',
        };
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'Não foi possível atualizar o app. Tente novamente.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final notes = releaseNotes(widget.release['notes'] as String? ?? '');
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _dismissed = true;
      },
      child: AlertDialog(
        icon: const Icon(Icons.system_update_rounded),
        title: Text('Nova versão ${widget.release['tag']}'),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (notes.isNotEmpty)
              for (final line in notes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text('• $line'),
                )
            else
              const Text('Uma nova versão do Miau Treino está disponível.'),
            if (_busy) ...[
              const SizedBox(height: 12),
              Text(
                _readyId != null
                    ? 'Preparando a instalação…'
                    : _progress == null
                    ? 'Baixando atualização…'
                    : 'Baixando atualização… ${(_progress! * 100).round()}%',
              ),
              const SizedBox(height: 8),
              LinearProgressIndicator(value: _progress),
            ],
            if (_error case final error?) ...[
              const SizedBox(height: 12),
              Text(
                error,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
        actions: [
          if (_error != null)
            TextButton(
              onPressed: _busy
                  ? null
                  : () => openOfficialReleasePage(context, widget.settings),
              child: const Text('Abrir no navegador'),
            ),
          TextButton(
            onPressed: () {
              _dismissed = true;
              Navigator.pop(context);
            },
            child: Text(_busy ? 'Fechar' : 'Agora não'),
          ),
          FilledButton(
            onPressed: _busy ? null : _update,
            child: Text(
              _readyId != null
                  ? 'Instalar'
                  : _error == null
                  ? 'Atualizar'
                  : 'Tentar novamente',
            ),
          ),
        ],
      ),
    );
  }
}

List<String> releaseNotes(String markdown) {
  const start = '<!-- MIAU:START -->';
  const end = '<!-- MIAU:END -->';
  final markerStart = markdown.indexOf(start);
  final markerEnd = markdown.indexOf(end);
  final source = markerStart >= 0 && markerEnd > markerStart
      ? markdown.substring(markerStart + start.length, markerEnd)
      : markdown;
  final result = <String>[];
  for (final raw in source.split('\n')) {
    final line = raw.trim();
    final lower = line.toLowerCase();
    if (lower.contains('full changelog') ||
        lower.contains('changelog completo')) {
      break;
    }
    if (line.isEmpty ||
        line.startsWith('#') ||
        line.startsWith('<!--') ||
        line.contains('/compare/') ||
        lower.startsWith('**new contributors**')) {
      continue;
    }
    final cleaned = line
        .replaceFirst(RegExp(r'^[-*]\s+'), '')
        .replaceFirst(RegExp(r'\s+by @.+$'), '')
        .replaceAllMapped(
          RegExp(r'\[([^\]]+)\]\([^)]+\)'),
          (match) => match[1]!,
        )
        .replaceAll(RegExp(r'[*\x60_]'), '')
        .trim();
    if (cleaned.isEmpty ||
        RegExp(
          r'^(chore|ci|test|build|style|refactor|merge)\b',
          caseSensitive: false,
        ).hasMatch(cleaned) ||
        cleaned.startsWith('https://') ||
        cleaned.startsWith('http://')) {
      continue;
    }
    if (!result.contains(cleaned)) result.add(cleaned);
    if (result.length >= 6) break;
  }
  return result;
}
