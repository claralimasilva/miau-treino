import 'dart:js_interop';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:web/web.dart' as web;

@JS('miauInstallAvailable')
external bool _available();
@JS('miauIsInstalled')
external bool _installed();
@JS('miauAppleMobile')
external bool _appleMobile();
@JS('miauInstallDismissed')
external bool _dismissed();
@JS('miauDismissInstall')
external void _dismiss();
@JS('miauPromptInstall')
external void _prompt();

class PwaInstallNotice extends StatefulWidget {
  const PwaInstallNotice({super.key, this.inSettings = false});
  final bool inSettings;

  @override
  State<PwaInstallNotice> createState() => _PwaInstallNoticeState();
}

class _PwaInstallNoticeState extends State<PwaInstallNotice> {
  late final JSFunction _listener;
  bool _hidden = false;

  @override
  void initState() {
    super.initState();
    _listener = ((web.Event event) {
      if (mounted) setState(() {});
    }).toJS;
    web.window.addEventListener('miau-install-change', _listener);
  }

  @override
  void dispose() {
    web.window.removeEventListener('miau-install-change', _listener);
    super.dispose();
  }

  Future<void> _appleInstructions() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Instalar no iPhone ou iPad'),
      scrollable: true,
      content: const Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('1. Abra o menu Compartilhar do navegador.'),
          SizedBox(height: 8),
          Text('2. Escolha Adicionar à Tela de Início.'),
          SizedBox(height: 8),
          Text('3. Confirme em Adicionar e abra o ícone Miau Treino.'),
          SizedBox(height: 12),
          Text(
            'Se a opção não aparecer, abra esta página no Safari. Entre na Conta Miau e restaure o backup no app instalado, se necessário.',
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Entendi'),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    if (_installed()) return const SizedBox.shrink();
    final appleHelp = !_available() && _appleMobile();
    if (!_available() && !appleHelp) {
      return widget.inSettings
          ? const ListTile(
              title: Text('Instalar na tela inicial'),
              subtitle: Text(
                'Se o navegador não oferecer instalação aqui, use a opção de adicionar à tela inicial no menu do navegador.',
              ),
            )
          : const SizedBox.shrink();
    }
    if (widget.inSettings) {
      return ListTile(
        leading: const Icon(Icons.install_mobile_rounded),
        title: const Text('Instalar app'),
        onTap: appleHelp ? _appleInstructions : () => _prompt(),
      );
    }
    if (_hidden || _dismissed()) return const SizedBox.shrink();
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 8, 8),
        child: Column(
          children: [
            Row(
              children: [
                const Icon(Icons.install_mobile_rounded),
                const SizedBox(width: 8),
                const Expanded(child: Text('Leve o Miau Treino com você!')),
                IconButton(
                  tooltip: 'Fechar aviso de instalação',
                  onPressed: () {
                    setState(() => _hidden = true);
                    _dismiss();
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: appleHelp ? _appleInstructions : () => _prompt(),
                child: const Text('Instalar app'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
