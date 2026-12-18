// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Optional, non-interactive illustrations of settings owned by Android.
class WorkoutMediaPermissionGuide extends StatefulWidget {
  const WorkoutMediaPermissionGuide({
    super.key,
    required this.openAppDetails,
    required this.openAccess,
  });

  final Future<bool> Function() openAppDetails;
  final Future<bool> Function() openAccess;

  @override
  State<WorkoutMediaPermissionGuide> createState() =>
      _WorkoutMediaPermissionGuideState();
}

class _WorkoutMediaPermissionGuideState
    extends State<WorkoutMediaPermissionGuide> {
  final _pages = PageController();
  int _step = 0;
  bool _opening = false;
  String? _fallback;

  static const _slides = [
    (
      title: 'A permissão é opcional',
      text:
          'O minirreprodutor começa desligado. O acesso do Android pode expor notificações sensíveis de outros apps. O Miau Treino usa apenas os dados e comandos da sessão de mídia, sem ler mensagens nem guardar histórico. O treino funciona normalmente sem esse acesso.',
      icon: Icons.shield_outlined,
      screen: 'Minirreprodutor Miau',
      landmark: 'Acesso às notificações',
      detail: 'Você decide se quer ativar',
    ),
    (
      title: 'Apareceu “Configuração restrita”?',
      text:
          'No Android 13 ou mais recente, essa proteção pode aparecer em apps instalados por APK. Nos ajustes do Miau Treino, procure o menu de três pontinhos. Se a opção aparecer e você quiser continuar, toque em “Permitir configurações restritas”. Se não viu o aviso, pule esta etapa. Volte a este guia e toque em Próxima etapa. Os nomes podem variar no Samsung One UI.',
      icon: Icons.more_vert,
      screen: 'Informações do app',
      landmark: 'Miau Treino',
      detail: 'Permitir configurações restritas',
    ),
    (
      title: 'Decida se quer liberar o acesso',
      text:
          'Abra o acesso às notificações do Android, escolha Minirreprodutor Miau (ou Miau Treino) e confirme apenas se quiser. Volte aos Ajustes do Miau Treino e ligue “Mostrar minirreprodutor” se estiver desligado. Para revogar, volte à mesma tela do Android e desative o acesso.',
      icon: Icons.notifications_outlined,
      screen: 'Acesso às notificações',
      landmark: 'Minirreprodutor Miau',
      detail: 'Permissão concedida por você no Android',
    ),
  ];

  Future<void> _open(Future<bool> Function() action, String fallback) async {
    if (_opening) return;
    setState(() {
      _opening = true;
      _fallback = null;
    });
    final opened = await action();
    if (!mounted) return;
    setState(() {
      _opening = false;
      _fallback = opened ? null : fallback;
    });
  }

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int step) => _pages.animateToPage(
    step,
    duration: const Duration(milliseconds: 220),
    curve: Curves.easeOutCubic,
  );

  void _changed(int step) => setState(() {
    _step = step;
    _fallback = null;
  });

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: const Text('Guia do minirreprodutor')),
      body: SafeArea(
        child: PageView.builder(
          controller: _pages,
          physics: _opening ? const NeverScrollableScrollPhysics() : null,
          onPageChanged: _changed,
          itemCount: _slides.length,
          itemBuilder: _buildSlide,
        ),
      ),
      bottomNavigationBar: SafeArea(
        minimum: const EdgeInsets.symmetric(horizontal: 20, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  for (var i = 0; i < _slides.length; i++)
                    Container(
                      margin: const EdgeInsets.symmetric(horizontal: 4),
                      width: i == _step ? 18 : 8,
                      height: 8,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: i == _step ? colors.primary : colors.outline,
                      ),
                    ),
                ],
              ),
            ),
            Wrap(
              spacing: 12,
              children: [
                if (_step > 0)
                  TextButton(
                    onPressed: _opening ? null : () => _go(_step - 1),
                    child: const Text('Voltar'),
                  ),
                if (_step < _slides.length - 1)
                  FilledButton(
                    onPressed: _opening ? null : () => _go(_step + 1),
                    child: const Text('Próxima etapa'),
                  ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Fechar guia'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildSlide(BuildContext context, int index) {
    final slide = _slides[index];
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return ListView(
      key: PageStorageKey(index),
      padding: const EdgeInsets.all(20),
      children: [
        Semantics(
          liveRegion: true,
          header: true,
          child: Text(
            'Etapa ${index + 1} de ${_slides.length}: ${slide.title}',
            style: theme.textTheme.titleLarge,
          ),
        ),
        const SizedBox(height: 12),
        if (index == 0) ...[
          Text(slide.text),
          const SizedBox(height: 16),
        ] else if (index == 1) ...[
          const Text(
            'Só prossiga se baixou o APK da fonte oficial e confia no app.',
          ),
          const SizedBox(height: 12),
        ],
        const Text('Ilustração do caminho, não é uma tela real'),
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 340),
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: colors.outline, width: 2),
                color: colors.surfaceContainer,
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 15),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Center(
                      child: Container(
                        width: 32,
                        height: 4,
                        decoration: BoxDecoration(
                          color: colors.outline,
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            slide.screen,
                            style: theme.textTheme.titleMedium,
                          ),
                        ),
                        if (index == 1)
                          DecoratedBox(
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: colors.primaryContainer,
                            ),
                            child: Padding(
                              padding: const EdgeInsets.all(8),
                              child: Icon(
                                Icons.more_vert,
                                color: colors.onPrimaryContainer,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const Divider(),
                    Row(
                      children: [
                        Icon(index == 1 ? Icons.apps_rounded : slide.icon),
                        const SizedBox(width: 10),
                        Expanded(child: Text(slide.landmark)),
                        if (index == 2)
                          ExcludeSemantics(
                            child: DecoratedBox(
                              decoration: BoxDecoration(
                                color: colors.primaryContainer,
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                child: Icon(
                                  Icons.toggle_on_outlined,
                                  color: colors.onPrimaryContainer,
                                  size: 32,
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    if (index == 1)
                      DecoratedBox(
                        decoration: BoxDecoration(
                          color: colors.primaryContainer,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Text(
                            slide.detail,
                            style: TextStyle(color: colors.onPrimaryContainer),
                          ),
                        ),
                      )
                    else
                      Text(slide.detail),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 12),
        if (index == 1)
          OutlinedButton(
            onPressed: _opening
                ? null
                : () => _open(
                    widget.openAppDetails,
                    'Abra manualmente: Configurações > Apps > Miau Treino.',
                  ),
            child: const Text('Abrir informações do app'),
          ),
        if (index == 2)
          OutlinedButton(
            onPressed: _opening
                ? null
                : () => _open(
                    widget.openAccess,
                    'Busque “Acesso às notificações” nas Configurações do Android.',
                  ),
            child: const Text('Abrir acesso às notificações'),
          ),
        if (index == _step && _fallback != null)
          Semantics(liveRegion: true, child: Text(_fallback!)),
        if (index != 0) ...[const SizedBox(height: 12), Text(slide.text)],
      ],
    );
  }
}
