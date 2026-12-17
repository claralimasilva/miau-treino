// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'cloud_panel.dart';
import 'miau_icon.dart';
import 'training_store.dart';

/// Uses the existing first-use profile marker, including restored profiles.
class TrainingWelcomeScreen extends StatefulWidget {
  const TrainingWelcomeScreen({super.key, required this.store});

  final TrainingStore store;

  @override
  State<TrainingWelcomeScreen> createState() => _TrainingWelcomeScreenState();
}

class _TrainingWelcomeScreenState extends State<TrainingWelcomeScreen> {
  late final _name = TextEditingController(text: widget.store.userName);
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _finish({required bool skipName}) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      // A restored profile must never be overwritten by onboarding.
      if (widget.store.shouldAskForName) {
        await widget.store.saveUserName(skipName ? '' : _name.text);
      }
      if (mounted) Navigator.of(context).pop();
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Não foi possível salvar. Tente novamente.'),
        ),
      );
    }
  }

  Future<void> _account() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (context) => Scaffold(
          appBar: AppBar(title: const Text('Sua Conta Miau')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const Text(
                      'Use a mesma conta dos outros aplicativos Miau. Se você já tem um backup, pode restaurá-lo aqui.',
                    ),
                    const SizedBox(height: 16),
                    CloudPanel(
                      store: widget.store,
                      onboarding: true,
                      onRestored: () async {},
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!mounted) return;
    if (!widget.store.shouldAskForName) {
      _name.text = widget.store.userName ?? '';
    }
    setState(() {});
  }

  Widget _feature(IconData icon, String title, String description) => Card(
    child: ListTile(
      leading: MiauIcon(icon, size: 32),
      title: Text(title),
      subtitle: Text(description),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return PopScope(
      canPop: false,
      child: Scaffold(
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: const Text('Miau Treino'),
          centerTitle: true,
        ),
        body: SafeArea(
          child: Column(
            children: [
              Expanded(
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Center(
                            child: Image.asset(
                              'assets/images/miau-treino-logo.webp',
                              height: 80,
                              fit: BoxFit.contain,
                              excludeFromSemantics: true,
                            ),
                          ),
                          const SizedBox(height: 16),
                          Text(
                            'Boas-vindas ao Miau Treino!',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.headlineSmall,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Seu companheiro de treino, do primeiro exercício à próxima conquista.',
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 16),
                          _feature(
                            Icons.fitness_center_rounded,
                            'Seus treinos',
                            'Monte fichas e acompanhe séries, cargas e descansos.',
                          ),
                          _feature(
                            Icons.insights_rounded,
                            'Sua evolução',
                            'Registre o histórico e acompanhe seus resultados.',
                          ),
                          _feature(
                            Icons.groups_rounded,
                            'Gymiau',
                            'Participe de grupos, compartilhe treinos e acompanhe seus amigos.',
                          ),
                          const SizedBox(height: 16),
                          FilledButton.tonalIcon(
                            onPressed: _busy ? null : _account,
                            icon: const Icon(Icons.cloud_outlined),
                            label: const Text('Acessar Conta Miau'),
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Entre, crie uma conta ou restaure seu backup. A conta é opcional: você também pode treinar offline.',
                            textAlign: TextAlign.center,
                          ),
                          if (widget.store.shouldAskForName) ...[
                            const SizedBox(height: 24),
                            const Text('Como podemos chamar você?'),
                            const SizedBox(height: 8),
                            TextField(
                              controller: _name,
                              enabled: !_busy,
                              textCapitalization: TextCapitalization.words,
                              textInputAction: TextInputAction.done,
                              onSubmitted: (_) => _finish(skipName: false),
                              decoration: const InputDecoration(
                                labelText: 'Nome',
                                prefixIcon: Icon(Icons.person_rounded),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                child: Center(
                  heightFactor: 1,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 520),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        FilledButton(
                          onPressed: _busy
                              ? null
                              : () => _finish(skipName: false),
                          child: const Text('Continuar'),
                        ),
                        TextButton(
                          onPressed: _busy
                              ? null
                              : () => _finish(skipName: true),
                          child: const Text('Agora não'),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
