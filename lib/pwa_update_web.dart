import 'dart:js_interop';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

import 'training_store.dart';

@JS('miauUpdateAvailable')
external bool _available();
@JS('miauUpdateMessage')
external String _message();
@JS('miauCheckUpdate')
external void _check();
@JS('miauApplyUpdate')
external void _apply();

class PwaUpdateNotice extends StatefulWidget {
  const PwaUpdateNotice({
    super.key,
    required this.store,
    this.inSettings = false,
  });

  final TrainingStore store;
  final bool inSettings;

  @override
  State<PwaUpdateNotice> createState() => _PwaUpdateNoticeState();
}

class _PwaUpdateNoticeState extends State<PwaUpdateNotice> {
  late final JSFunction _listener;
  bool _busy = false;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _listener = ((web.Event event) {
      if (mounted) setState(() {});
    }).toJS;
    web.window.addEventListener('miau-update-change', _listener);
  }

  @override
  void dispose() {
    web.window.removeEventListener('miau-update-change', _listener);
    super.dispose();
  }

  bool get _safe => !widget.store.workoutActive && !widget.store.cloudApplying;

  Future<void> _install() async {
    if (_busy || !_safe) return;
    setState(() => _busy = true);
    try {
      await widget.store.waitForWrites();
      if (!mounted || !_safe) return;
      if (ModalRoute.of(context)?.isCurrent != true) return;
      _apply();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível atualizar agora.')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) {
      final available = _available();
      if (!widget.inSettings && (!available || _dismissed)) {
        return const SizedBox.shrink();
      }
      final message = _message();
      return Card(
        child: Padding(
          padding: const EdgeInsets.all(10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(Icons.system_update_alt_rounded),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      available ? 'Nova versão disponível' : 'Atualização web',
                    ),
                  ),
                  if (!widget.inSettings)
                    IconButton(
                      tooltip: 'Fechar aviso de atualização',
                      onPressed: () => setState(() => _dismissed = true),
                      icon: const Icon(Icons.close_rounded),
                    ),
                ],
              ),
              if (message.isNotEmpty) Text(message),
              if (available && !_safe)
                const Text(
                  'Finalize o treino ou a sincronização antes de atualizar.',
                ),
              if (available)
                TextButton(
                  onPressed: _busy || !_safe ? null : _install,
                  child: const Text('Atualizar agora'),
                )
              else
                TextButton(
                  onPressed: _busy ? null : () => _check(),
                  child: const Text('Verificar atualização web'),
                ),
            ],
          ),
        ),
      );
    },
  );
}
