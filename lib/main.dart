import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'miau_icon.dart';
import 'models.dart';
import 'training_store.dart';
import 'app_settings.dart';
import 'reports_screen.dart';

const _pink = Color(0xFFD84678);
const _ink = Color(0xFF302630);
const _paper = Color(0xFFFFF8FA);
const _softPink = Color(0xFFFFE8EF);
const _appInfoChannel = MethodChannel('miau_treino/app_info');
const _restNotificationChannel = MethodChannel(
  'com.clara.miautreino/workout_notifications',
);

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeDateFormatting('pt_BR');
  runApp(const MiauTreinoApp());
  unawaited(AppSettings().checkForUpdatesIfEnabled());
}

class MiauTreinoApp extends StatefulWidget {
  const MiauTreinoApp({super.key});

  @override
  State<MiauTreinoApp> createState() => _MiauTreinoAppState();
}

class _MiauTreinoAppState extends State<MiauTreinoApp> {
  final _store = TrainingStore();
  late final Future<void> _ready = _store.load();

  @override
  void dispose() {
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Miau Treino',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      useMaterial3: true,
      colorScheme: ColorScheme.fromSeed(
        seedColor: _pink,
        primary: _pink,
        surface: _paper,
      ),
      scaffoldBackgroundColor: _paper,
      textTheme: const TextTheme(
        headlineSmall: TextStyle(
          color: _ink,
          fontWeight: FontWeight.w800,
          letterSpacing: -0.4,
        ),
        titleLarge: TextStyle(color: _ink, fontWeight: FontWeight.w800),
        titleMedium: TextStyle(color: _ink, fontWeight: FontWeight.w700),
        bodyMedium: TextStyle(color: _ink),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: _paper,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
    ),
    // ignore: deprecated_member_use
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('pt', 'BR')],
    home: FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator(color: _pink)),
          );
        }
        return HomeShell(store: _store);
      },
    ),
  );
}

class HomeShell extends StatefulWidget {
  const HomeShell({required this.store, super.key});
  final TrainingStore store;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && widget.store.shouldAskForName) {
        _showUserNameEditor(context, widget.store, firstUse: true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      _TodayScreen(
        store: widget.store,
        onTrainings: () => setState(() => _tab = 1),
      ),
      _TrainingsScreen(store: widget.store),
      _HistoryScreen(store: widget.store),
      _SettingsScreen(store: widget.store),
    ];
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _pink,
        foregroundColor: Colors.white,
        titleSpacing: 20,
        title: Row(
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: const BoxDecoration(
                color: Colors.white,
                shape: BoxShape.circle,
              ),
              alignment: Alignment.center,
              child: const MiauIcon(Icons.pets_rounded, color: _pink),
            ),
            const SizedBox(width: 11),
            const Expanded(
              child: Text(
                'Miau Treino',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Lembrete da mensalidade',
            onPressed: () => setState(() => _tab = 3),
            icon: const Icon(Icons.notifications_none_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SafeArea(
        top: false,
        child: AnimatedSwitcher(
          duration: reduceMotion
              ? Duration.zero
              : const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) => FadeTransition(
            opacity: animation,
            child: SlideTransition(
              position: Tween<Offset>(
                begin: const Offset(0, 0.025),
                end: Offset.zero,
              ).animate(animation),
              child: child,
            ),
          ),
          child: KeyedSubtree(key: ValueKey(_tab), child: pages[_tab]),
        ),
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (value) => setState(() => _tab = value),
        labelBehavior: MediaQuery.textScalerOf(context).scale(12) > 18
            ? NavigationDestinationLabelBehavior.onlyShowSelected
            : NavigationDestinationLabelBehavior.alwaysShow,
        backgroundColor: Colors.white,
        indicatorColor: _softPink,
        destinations: const [
          NavigationDestination(
            icon: MiauIcon(Icons.pets_rounded),
            label: 'Hoje',
          ),
          NavigationDestination(
            icon: MiauIcon(Icons.fitness_center_rounded),
            label: 'Treinos',
          ),
          NavigationDestination(
            icon: MiauIcon(Icons.calendar_month_rounded),
            label: 'Histórico',
          ),
          NavigationDestination(
            icon: MiauIcon(Icons.tune_rounded),
            label: 'Ajustes',
          ),
        ],
      ),
    );
  }
}

class _TodayScreen extends StatelessWidget {
  const _TodayScreen({required this.store, required this.onTrainings});
  final TrainingStore store;
  final VoidCallback onTrainings;

  Workout _todayWorkout(List<Workout> workouts) {
    final index = (DateTime.now().weekday - 1) % workouts.length;
    return workouts[index];
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) {
      final data = store.data;
      final workout = _todayWorkout(data.workouts);
      final doneToday = data.history
          .where((item) => DateUtils.isSameDay(item.date, DateTime.now()))
          .length;
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
        children: [
          Text(
            _greeting(store.userName),
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 4),
          Text(
            DateFormat("EEEE, d 'de' MMMM", 'pt_BR').format(DateTime.now()),
            style: TextStyle(color: _ink.withValues(alpha: 0.62)),
          ),
          const SizedBox(height: 18),
          _HeroWorkoutCard(
            workout: workout,
            onStart: () => _startWorkout(context, store, workout),
            onAll: onTrainings,
          ),
          const SizedBox(height: 17),
          Row(
            children: [
              Expanded(
                child: _MetricCard(
                  icon: Icons.local_fire_department_rounded,
                  title: '$doneToday',
                  subtitle: 'treinos hoje',
                  color: const Color(0xFFFFA747),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MetricCard(
                  icon: Icons.sports_gymnastics_rounded,
                  title: '${data.history.length}',
                  subtitle: 'treinos feitos',
                  color: _pink,
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          const _SectionTitle(
            title: 'Lembrete da mensalidade',
            caption: 'Só para você não esquecer',
          ),
          const SizedBox(height: 10),
          _PaymentCard(
            data: data,
            onEdit: () => _showPaymentEditor(context, store),
          ),
          const SizedBox(height: 22),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Expanded(child: _SectionTitle(title: 'Seus treinos')),
              TextButton(
                onPressed: onTrainings,
                child: const Text('Ver todos'),
              ),
            ],
          ),
          ...data.workouts
              .take(3)
              .map(
                (item) => _WorkoutRow(
                  workout: item,
                  onStart: () => _startWorkout(context, store, item),
                  onEdit: () => _showWorkoutEditor(context, store, item),
                ),
              ),
        ],
      );
    },
  );
}

String _greeting(String? name) {
  final hour = DateTime.now().hour;
  final greeting = hour < 12
      ? 'Bom dia'
      : hour < 18
      ? 'Boa tarde'
      : 'Boa noite';
  final trimmedName = name?.trim();
  return trimmedName == null || trimmedName.isEmpty
      ? '$greeting! 🐱'
      : '$greeting, $trimmedName! 🐱';
}

class _HeroWorkoutCard extends StatelessWidget {
  const _HeroWorkoutCard({
    required this.workout,
    required this.onStart,
    required this.onAll,
  });
  final Workout workout;
  final VoidCallback onStart;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      gradient: const LinearGradient(
        colors: [_pink, Color(0xFFB93366)],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(26),
      boxShadow: [
        BoxShadow(
          color: _pink.withValues(alpha: 0.2),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'TREINO DE HOJE',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.8),
                      fontSize: 11,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 1.2,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    workout.name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${workout.exercises.length} exercícios · do seu jeito',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.9),
                    ),
                  ),
                ],
              ),
            ),
            const MiauIcon(
              Icons.fitness_center_rounded,
              size: 54,
              color: Colors.white,
            ),
          ],
        ),
        if (workout.exercises.isNotEmpty) ...[
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Text(
              workout.exercises
                  .take(3)
                  .map((exercise) => exercise.name)
                  .join('  ·  '),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white, height: 1.4),
            ),
          ),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: onStart,
                icon: const Icon(Icons.play_arrow_rounded),
                label: const Text('Começar treino'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: _pink,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
            const SizedBox(width: 10),
            IconButton.filledTonal(
              onPressed: onAll,
              tooltip: 'Ver treinos',
              icon: const Icon(Icons.arrow_forward_rounded),
              style: IconButton.styleFrom(
                backgroundColor: Colors.white.withValues(alpha: 0.18),
                foregroundColor: Colors.white,
              ),
            ),
          ],
        ),
      ],
    ),
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.color,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(15),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: _softPink),
    ),
    child: Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.12),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 21),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: _ink.withValues(alpha: 0.62),
                ),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _AppAboutCard extends StatelessWidget {
  const _AppAboutCard();

  Future<String> _version() async {
    try {
      final info = await _appInfoChannel.invokeMapMethod<String, dynamic>(
        'getVersion',
      );
      final name = info?['name'] as String?;
      final build = info?['build'] as int?;
      if (name == null || name.isEmpty) return 'Não disponível';
      return build == null ? name : '$name ($build)';
    } on PlatformException {
      return 'Não disponível';
    }
  }

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(17),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Row(
      children: [
        const Icon(Icons.favorite_rounded, color: _pink),
        const SizedBox(width: 11),
        const Expanded(
          child: Text(
            'Feito por: Clara Cavalcante',
            style: TextStyle(fontWeight: FontWeight.w700),
          ),
        ),
        FutureBuilder<String>(
          future: _version(),
          builder: (context, snapshot) => Text(
            snapshot.data ?? 'Versão…',
            style: TextStyle(
              fontSize: 12,
              color: _ink.withValues(alpha: 0.62),
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    ),
  );
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({required this.data, required this.onEdit});
  final TrainingData data;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final due = data.paymentDue;
    if (due == null) {
      return _InfoCard(
        icon: Icons.notifications_active_outlined,
        title: 'Configure o vencimento',
        message: 'Assim o Miau Treino lembra você de levar o dinheiro da mensalidade.',
        action: 'Adicionar lembrete',
        onTap: onEdit,
      );
    }
    final days = DateUtils.dateOnly(due)
        .difference(DateUtils.dateOnly(DateTime.now()))
        .inDays;
    final message = days < 0
        ? 'A mensalidade venceu há ${days.abs()} ${days.abs() == 1 ? 'dia' : 'dias'}.'
        : days == 0
        ? 'Vence hoje. Não esqueça de levar o dinheiro!'
        : 'Vence em $days ${days == 1 ? 'dia' : 'dias'}. Já deixe separado.';
    final money = data.monthlyAmount > 0
        ? ' · ${NumberFormat.simpleCurrency(locale: 'pt_BR').format(data.monthlyAmount)}'
        : '';
    return _InfoCard(
      icon: Icons.calendar_month_rounded,
      title: '${DateFormat("d 'de' MMMM", 'pt_BR').format(due)}$money',
      message: message,
      action: 'Editar lembrete',
      onTap: onEdit,
      highlight: days <= 3,
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.message,
    required this.action,
    this.onTap,
    this.highlight = false,
  });
  final IconData icon;
  final String title;
  final String message;
  final String action;
  final VoidCallback? onTap;
  final bool highlight;

  @override
  Widget build(BuildContext context) => Material(
    color: highlight ? const Color(0xFFFFF0E4) : Colors.white,
    borderRadius: BorderRadius.circular(20),
    child: InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              width: 42,
              height: 42,
              decoration: const BoxDecoration(
                color: _softPink,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: _pink),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    message,
                    style: TextStyle(
                      fontSize: 13,
                      color: _ink.withValues(alpha: 0.7),
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    action,
                    style: const TextStyle(
                      color: _pink,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.chevron_right_rounded, color: _pink),
          ],
        ),
      ),
    ),
  );
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.title, this.caption});
  final String title;
  final String? caption;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
      ),
      if (caption != null) ...[
        const SizedBox(height: 2),
        Text(
          caption!,
          style: TextStyle(fontSize: 12, color: _ink.withValues(alpha: 0.58)),
        ),
      ],
    ],
  );
}

class _TrainingsScreen extends StatelessWidget {
  const _TrainingsScreen({required this.store});
  final TrainingStore store;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const _SectionTitle(
          title: 'Sua ficha',
          caption: 'Ajuste cada exercício para o seu momento.',
        ),
        const SizedBox(height: 16),
        ...store.data.workouts.map(
          (workout) => _WorkoutRow(
            workout: workout,
            onStart: () => _startWorkout(context, store, workout),
            onEdit: () => _showWorkoutEditor(context, store, workout),
          ),
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => _addWorkout(context, store),
          icon: const Icon(Icons.add_rounded),
          label: const Text('Criar treino'),
          style: OutlinedButton.styleFrom(
            foregroundColor: _pink,
            side: const BorderSide(color: _pink),
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
        ),
      ],
    ),
  );
}

class _WorkoutRow extends StatelessWidget {
  const _WorkoutRow({
    required this.workout,
    required this.onStart,
    required this.onEdit,
  });
  final Workout workout;
  final VoidCallback onStart;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: _softPink),
    ),
    child: Padding(
      padding: const EdgeInsets.all(15),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 43,
                height: 43,
                decoration: const BoxDecoration(
                  color: _softPink,
                  shape: BoxShape.circle,
                ),
                child: const MiauIcon(
                  Icons.fitness_center_rounded,
                  color: _pink,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      workout.name,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      '${workout.exercises.length} exercícios',
                      style: TextStyle(
                        fontSize: 12,
                        color: _ink.withValues(alpha: 0.62),
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: onEdit,
                tooltip: 'Editar exercícios',
                icon: const Icon(Icons.edit_outlined, color: _pink),
              ),
            ],
          ),
          const SizedBox(height: 11),
          Text(
            workout.exercises.map((exercise) => exercise.name).join('  ·  '),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12, color: _ink.withValues(alpha: 0.72)),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: FilledButton.icon(
              onPressed: onStart,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Iniciar treino'),
            ),
          ),
        ],
      ),
    ),
  );
}

class _HistoryScreen extends StatelessWidget {
  const _HistoryScreen({required this.store});
  final TrainingStore store;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) {
      final history = store.data.history;
      return ListView(
        padding: const EdgeInsets.all(18),
        children: [
          const _SectionTitle(
            title: 'Histórico',
            caption: 'Cada treino conta. 💪',
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => ReportsScreen(store: store),
              ),
            ),
            icon: const Icon(Icons.insights_rounded),
            label: const Text('Ver relatórios'),
            style: OutlinedButton.styleFrom(
              foregroundColor: _pink,
              side: const BorderSide(color: _pink),
              padding: const EdgeInsets.symmetric(vertical: 13),
            ),
          ),
          const SizedBox(height: 12),
          if (history.isEmpty)
            const _InfoCard(
              icon: Icons.event_note_rounded,
              title: 'Seu primeiro treino está esperando',
              message: 'Quando terminar um treino, ele aparece aqui para você acompanhar sua constância.',
              action: 'Vamos começar?',
            )
          else
            ...history.map(
              (item) => Container(
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(15),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: const BoxDecoration(
                        color: _softPink,
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.check_rounded, color: _pink),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.name,
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                          Text(
                            DateFormat(
                              "d MMM · HH:mm",
                              'pt_BR',
                            ).format(item.date),
                            style: TextStyle(
                              fontSize: 12,
                              color: _ink.withValues(alpha: 0.62),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${item.minutes} min',
                      style: const TextStyle(
                        color: _pink,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      );
    },
  );
}

class _SettingsScreen extends StatefulWidget {
  const _SettingsScreen({required this.store});
  final TrainingStore store;

  @override
  State<_SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<_SettingsScreen> {
  final _settings = AppSettings();
  bool _loading = true;
  bool _notificationsEnabled = false;
  bool _automaticUpdatesEnabled = false;
  bool _busy = false;
  String? _updateMessage;
  String? _currentVersion;

  @override
  void initState() {
    super.initState();
    _loadSettings();
  }

  Future<void> _loadSettings() async {
    final values = await _settings.load();
    if (!mounted) return;
    setState(() {
      _notificationsEnabled = values.notificationsEnabled;
      _automaticUpdatesEnabled = values.automaticUpdatesEnabled;
      _loading = false;
    });
  }

  Future<void> _toggleNotifications(bool enabled) async {
    setState(() => _busy = true);
    try {
      final accepted = await _settings.setNotificationsEnabled(enabled);
      if (!mounted) return;
      setState(() {
        _notificationsEnabled = accepted;
        _updateMessage = enabled && !accepted
            ? 'Permissão de notificações não concedida. Você pode ativá-la nas configurações do Android.'
            : null;
      });
    } catch (_) {
      if (mounted) {
        setState(() {
          _notificationsEnabled = false;
          _updateMessage =
              'Não foi possível alterar a permissão de notificações.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleAutomaticUpdates(bool enabled) async {
    await _settings.setAutomaticUpdatesEnabled(enabled);
    if (!mounted) return;
    setState(() {
      _automaticUpdatesEnabled = enabled;
      _updateMessage = enabled
          ? 'Verificando atualizações do GitHub…'
          : 'Atualizações automáticas desativadas.';
    });
    if (enabled) unawaited(_checkForUpdate(downloadAutomatically: true));
  }

  Future<void> _checkForUpdate({required bool downloadAutomatically}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _updateMessage = 'Verificando a versão mais recente…';
    });
    try {
      final release = await _settings.checkForUpdate();
      if (!mounted) return;
      final available = release['available'] == true;
      final tag = release['tag'] as String? ?? '';
      setState(() {
        _currentVersion = release['currentVersion'] as String?;
        _updateMessage = available
            ? 'A versão $tag está disponível.'
            : 'Você já está usando a versão mais recente.';
      });
      if (available && downloadAutomatically && _automaticUpdatesEnabled) {
        final shouldDownload = await _settings.shouldDownloadTag(tag);
        if (shouldDownload) {
          await _settings.downloadAndInstall(release['downloadUrl'] as String);
          await _settings.rememberDownloadedTag(tag);
          if (mounted) {
            setState(
              () => _updateMessage = 'Download iniciado. O Android mostrará a confirmação para instalar.',
            );
          }
        }
      }
    } on PlatformException catch (error) {
      if (mounted) {
        final message = error.code == 'missing_apk'
            ? 'A release mais recente não contém o APK para Android.'
            : 'Não foi possível verificar a atualização. Confira sua conexão e tente novamente.';
        setState(() => _updateMessage = message);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _updateMessage = 'Não foi possível verificar a atualização. Confira sua conexão e tente novamente.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const _SectionTitle(
          title: 'Ajustes',
          caption: 'O app é seu. Deixe do seu jeito.',
        ),
        const SizedBox(height: 16),
        _UserNameCard(store: widget.store),
        const SizedBox(height: 12),
        _PaymentCard(
          data: widget.store.data,
          onEdit: () => _showPaymentEditor(context, widget.store),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Notificações e atualizações',
                style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
              ),
              const SizedBox(height: 4),
              Text(
                'Escolha quais avisos e atualizações o app pode buscar.',
                style: TextStyle(
                  fontSize: 13,
                  color: _ink.withValues(alpha: 0.7),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _notificationsEnabled,
                onChanged: _loading || _busy ? null : _toggleNotifications,
                title: const Text('Ativar notificações'),
                subtitle: const Text('Para avisos e lembretes do app.'),
                activeTrackColor: _pink,
              ),
              const Divider(height: 1),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                value: _automaticUpdatesEnabled,
                onChanged: _loading || _busy ? null : _toggleAutomaticUpdates,
                title: const Text('Baixar atualizações automaticamente'),
                subtitle: const Text(
                  'Busca APKs novos no GitHub quando o app é aberto. O Android sempre pede confirmação para instalar.',
                ),
                activeTrackColor: _pink,
              ),
              if (_loading || _busy) ...[
                const SizedBox(height: 8),
                const LinearProgressIndicator(color: _pink),
              ],
              if (_updateMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  _currentVersion == null
                      ? _updateMessage!
                      : '$_updateMessage\nVersão instalada: $_currentVersion',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.4,
                    color: _ink.withValues(alpha: 0.72),
                  ),
                ),
              ],
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: _loading || _busy
                      ? null
                      : () => _checkForUpdate(
                          downloadAutomatically: _automaticUpdatesEnabled,
                        ),
                  icon: const Icon(Icons.system_update_alt_rounded),
                  label: const Text('Verificar atualização'),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(17),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(20),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Seus dados ficam no aparelho',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              SizedBox(height: 5),
              Text(
                'Treinos, cargas e histórico são salvos localmente. Sem conta e sem vínculo com a academia.',
                style: TextStyle(fontSize: 13, height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const _AppAboutCard(),
      ],
    ),
  );
}

class _UserNameCard extends StatelessWidget {
  const _UserNameCard({required this.store});
  final TrainingStore store;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: const CircleAvatar(
        backgroundColor: _softPink,
        child: Icon(Icons.person_rounded, color: _pink),
      ),
      title: const Text('Seu nome'),
      subtitle: Text(store.userName ?? 'Toque para adicionar'),
      trailing: const Icon(Icons.edit_rounded, color: _pink),
      onTap: () => _showUserNameEditor(context, store),
    ),
  );
}

Future<void> _showUserNameEditor(
  BuildContext context,
  TrainingStore store, {
  bool firstUse = false,
}) async {
  var editedName = store.userName ?? '';
  final name = await showDialog<String>(
    context: context,
    barrierDismissible: !firstUse,
    builder: (dialogContext) => AlertDialog(
      title: Text(firstUse ? 'Boas-vindas ao Miau Treino!' : 'Seu nome'),
      content: TextFormField(
        initialValue: editedName,
        onChanged: (value) => editedName = value,
        autofocus: true,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Como podemos chamar você?',
        ),
      ),
      actions: [
        if (firstUse)
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, ''),
            child: const Text('Agora não'),
          )
        else
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, editedName),
          child: Text(firstUse ? 'Continuar' : 'Salvar'),
        ),
      ],
    ),
  );
  if (name != null) await store.saveUserName(name);
}

void _startWorkout(BuildContext context, TrainingStore store, Workout workout) {
  final reduceMotion = MediaQuery.of(context).disableAnimations;
  Navigator.of(context).push(
    PageRouteBuilder<void>(
      pageBuilder: (_, animation, secondaryAnimation) =>
          _SessionScreen(store: store, workout: workout),
      transitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 260),
      reverseTransitionDuration: reduceMotion
          ? Duration.zero
          : const Duration(milliseconds: 220),
      transitionsBuilder: (_, animation, secondaryAnimation, child) {
        final curved = CurvedAnimation(
          parent: animation,
          curve: Curves.easeOutCubic,
          reverseCurve: Curves.easeInCubic,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween<Offset>(
              begin: const Offset(0, 0.035),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    ),
  );
}

Future<void> _showWorkoutEditor(
  BuildContext context,
  TrainingStore store,
  Workout workout,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: _paper,
    builder: (sheetContext) => ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final current = store.data.workouts
            .where((item) => item.id == workout.id)
            .firstOrNull;
        return current == null
            ? const SizedBox.shrink()
            : _WorkoutEditor(store: store, workout: current);
      },
    ),
  );
}

class _WorkoutEditor extends StatelessWidget {
  const _WorkoutEditor({required this.store, required this.workout});

  final TrainingStore store;
  final Workout workout;

  @override
  Widget build(BuildContext context) => SafeArea(
    child: Padding(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 22),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Center(
            child: Container(
              width: 42,
              height: 4,
              decoration: BoxDecoration(
                color: _ink.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(workout.name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Toque em um exercício para ajustar séries, repetições, carga e descanso.',
            style: TextStyle(fontSize: 13, color: _ink.withValues(alpha: 0.65)),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ListView(
              shrinkWrap: true,
              children: [
                ...workout.exercises.map(
                  (exercise) => Material(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const CircleAvatar(
                        backgroundColor: _softPink,
                        child: Icon(Icons.fitness_center_rounded, color: _pink),
                      ),
                      title: Text(
                        exercise.name,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      subtitle: Text(
                        '${exercise.sets} séries · ${exercise.reps} rep · ${_weightText(exercise.weight)} · ${exercise.restSeconds}s descanso',
                      ),
                      trailing: const Icon(Icons.tune_rounded, color: _pink),
                      onTap: () async {
                        final changed = await _editExercise(context, exercise);
                        if (changed != null) {
                          final exercises = [...workout.exercises];
                          exercises[exercises.indexWhere(
                                (item) => item.id == exercise.id,
                              )] =
                              changed;
                          await store.saveWorkout(
                            workout.copyWith(exercises: exercises),
                          );
                        }
                      },
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () async {
                    final newExercise = await _editExercise(
                      context,
                      Exercise(
                        id: DateTime.now().microsecondsSinceEpoch.toString(),
                        name: '',
                        focus: '',
                      ),
                    );
                    if (newExercise != null &&
                        newExercise.name.trim().isNotEmpty) {
                      await store.saveWorkout(
                        workout.copyWith(
                          exercises: [...workout.exercises, newExercise],
                        ),
                      );
                    }
                  },
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Adicionar exercício'),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

Future<Exercise?> _editExercise(BuildContext context, Exercise exercise) =>
    showDialog<Exercise>(
      context: context,
      builder: (_) => _ExerciseDialog(exercise: exercise),
    );

class _ExerciseDialog extends StatefulWidget {
  const _ExerciseDialog({required this.exercise});

  final Exercise exercise;

  @override
  State<_ExerciseDialog> createState() => _ExerciseDialogState();
}

class _ExerciseDialogState extends State<_ExerciseDialog> {
  late final name = TextEditingController(text: widget.exercise.name);
  late final focus = TextEditingController(text: widget.exercise.focus);
  late final sets = TextEditingController(text: '${widget.exercise.sets}');
  late final reps = TextEditingController(text: '${widget.exercise.reps}');
  late final weight = TextEditingController(
    text: widget.exercise.weight == 0
        ? ''
        : _weightText(widget.exercise.weight),
  );
  late final rest = TextEditingController(
    text: '${widget.exercise.restSeconds}',
  );

  @override
  void dispose() {
    name.dispose();
    focus.dispose();
    sets.dispose();
    reps.dispose();
    weight.dispose();
    rest.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    backgroundColor: Colors.white,
    title: const Text('Ajustar exercício'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextField(
            controller: name,
            decoration: const InputDecoration(labelText: 'Exercício'),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: focus,
            decoration: const InputDecoration(labelText: 'Grupo muscular'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(child: _numberField(sets, 'Séries')),
              const SizedBox(width: 8),
              Expanded(child: _numberField(reps, 'Repetições')),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: _numberField(weight, 'Carga (kg)', decimal: true),
              ),
              const SizedBox(width: 8),
              Expanded(child: _numberField(rest, 'Descanso (s)')),
            ],
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancelar'),
      ),
      FilledButton(
        onPressed: () {
          final nextSets = int.tryParse(sets.text) ?? 3;
          final nextReps = int.tryParse(reps.text) ?? 12;
          final nextRest = int.tryParse(rest.text) ?? 60;
          if (name.text.trim().isEmpty ||
              nextSets < 1 ||
              nextReps < 1 ||
              nextRest < 0) {
            return;
          }
          Navigator.pop(
            context,
            widget.exercise.copyWith(
              name: name.text.trim(),
              focus: focus.text.trim().isEmpty ? 'Geral' : focus.text.trim(),
              sets: nextSets.clamp(1, 20).toInt(),
              reps: nextReps.clamp(1, 100).toInt(),
              weight: double.tryParse(weight.text.replaceAll(',', '.')) ?? 0,
              restSeconds: nextRest.clamp(0, 600).toInt(),
            ),
          );
        },
        child: const Text('Salvar'),
      ),
    ],
  );
}

Widget _numberField(
  TextEditingController controller,
  String label, {
  bool decimal = false,
}) => TextField(
  controller: controller,
  keyboardType: TextInputType.numberWithOptions(decimal: decimal),
  decoration: InputDecoration(labelText: label),
);

Future<void> _addWorkout(BuildContext context, TrainingStore store) async {
  var draftName = '';
  final name = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Novo treino'),
      content: TextFormField(
        onChanged: (value) => draftName = value,
        autofocus: true,
        decoration: const InputDecoration(
          labelText: 'Nome, por exemplo: Treino D',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, draftName.trim()),
          child: const Text('Criar'),
        ),
      ],
    ),
  );
  if (name != null && name.isNotEmpty) await store.addWorkout(name);
}

Future<void> _showPaymentEditor(
  BuildContext context,
  TrainingStore store,
) async {
  final current = store.data;
  var dueDate =
      current.paymentDue ?? DateTime.now().add(const Duration(days: 30));
  var amount = current.monthlyAmount > 0
      ? _weightText(current.monthlyAmount)
      : '';
  await showDialog<void>(
    context: context,
    builder: (dialogContext) => StatefulBuilder(
      builder: (dialogContext, setDialogState) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Lembrete da mensalidade'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Configure o vencimento para ver o aviso na tela inicial.',
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: () async {
                final today = DateUtils.dateOnly(DateTime.now());
                final firstDate = today.subtract(const Duration(days: 365));
                final lastDate = today.add(const Duration(days: 730));
                final safeInitialDate = dueDate.isBefore(firstDate)
                    ? firstDate
                    : dueDate.isAfter(lastDate)
                    ? lastDate
                    : dueDate;
                final selected = await showDatePicker(
                  context: dialogContext,
                  initialDate: safeInitialDate,
                  firstDate: firstDate,
                  lastDate: lastDate,
                  locale: const Locale('pt', 'BR'),
                );
                if (selected != null) setDialogState(() => dueDate = selected);
              },
              icon: const Icon(Icons.calendar_month_rounded),
              label: Text(
                DateFormat("d 'de' MMMM 'de' y", 'pt_BR').format(dueDate),
              ),
            ),
            const SizedBox(height: 8),
            TextFormField(
              initialValue: amount,
              onChanged: (value) => amount = value,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Valor (opcional)',
                prefixText: 'R\$ ',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () async {
              final value = double.tryParse(amount.replaceAll(',', '.')) ?? 0;
              await store.savePayment(
                dueDate: dueDate,
                amount: value < 0 ? 0 : value,
              );
              if (dialogContext.mounted) Navigator.pop(dialogContext);
            },
            child: const Text('Salvar'),
          ),
        ],
      ),
    ),
  );
}

class _SessionScreen extends StatefulWidget {
  const _SessionScreen({required this.store, required this.workout});
  final TrainingStore store;
  final Workout workout;

  @override
  State<_SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<_SessionScreen> {
  late Workout _workout;
  late List<int> _completed;
  late final DateTime _started = DateTime.now();
  Timer? _clock;
  int _elapsed = 0;
  int _restRemaining = 0;
  int _exerciseIndex = 0;
  bool _finished = false;
  bool _finishing = false;
  Future<void>? _sessionOverlay;

  @override
  void initState() {
    super.initState();
    _workout = widget.workout;
    _completed = _workout.exercises.map((_) => 0).toList();
    _clock = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      var restEnded = false;
      setState(() {
        _elapsed++;
        if (_restRemaining > 0) {
          _restRemaining--;
          if (_restRemaining == 0) {
            restEnded = true;
            _advanceAfterRest();
          }
        }
      });
      if (restEnded) {
        unawaited(_notifyRestFinished());
        if (_finished) unawaited(_finish());
      }
    });
  }

  @override
  void dispose() {
    _clock?.cancel();
    super.dispose();
  }

  Exercise get _exercise => _workout.exercises[_exerciseIndex];
  int get _done => _completed[_exerciseIndex];
  int get _durationMinutes => _elapsed == 0 ? 1 : (_elapsed + 59) ~/ 60;

  Color _setIndicatorColor(int index) {
    if (_restRemaining > 0 && index == _done - 1) {
      return const Color(0xFF8E66CF);
    }
    if (index < _done) return const Color(0xFF72D47D);
    return _softPink;
  }

  Color _setNumberColor(int index) => index < _done ? Colors.white : _pink;

  String get _primaryActionLabel {
    if (_restRemaining > 0) return 'Pular descanso';
    if (_done + 1 >= _exercise.sets &&
        _exerciseIndex == _workout.exercises.length - 1) {
      return 'Concluir treino';
    }
    return 'Série concluída';
  }

  void _updateCurrentExercise({double? weight, int? reps}) {
    final exercises = [..._workout.exercises];
    exercises[_exerciseIndex] = _exercise.copyWith(weight: weight, reps: reps);
    setState(() => _workout = _workout.copyWith(exercises: exercises));
    unawaited(widget.store.saveWorkout(_workout));
  }

  Future<void> _editCurrentWorkout() async {
    final editor = _showWorkoutEditor(context, widget.store, _workout);
    _sessionOverlay = editor;
    await editor;
    _sessionOverlay = null;
    if (!mounted || _finishing) return;
    final updated = widget.store.data.workouts.firstWhere(
      (workout) => workout.id == _workout.id,
      orElse: () => _workout,
    );
    setState(() {
      _workout = updated;
      _completed = List.generate(
        updated.exercises.length,
        (index) => index < _completed.length
            ? _completed[index].clamp(0, updated.exercises[index].sets).toInt()
            : 0,
      );
      _exerciseIndex = _exerciseIndex
          .clamp(0, updated.exercises.length - 1)
          .toInt();
    });
  }

  void _advanceAfterRest() {
    if (_completed[_exerciseIndex] < _exercise.sets) return;
    if (_exerciseIndex < _workout.exercises.length - 1) {
      _exerciseIndex++;
    } else {
      _finished = true;
    }
  }

  void _markSet() {
    if (_finished || _restRemaining > 0) return;
    final restSeconds = _exercise.restSeconds;
    setState(() {
      if (_done < _exercise.sets) _completed[_exerciseIndex] = _done + 1;
      if (restSeconds > 0) {
        _restRemaining = restSeconds;
      } else {
        _advanceAfterRest();
      }
    });
    if (_finished) unawaited(_finish());
  }

  void _skipRest() {
    if (_finished || _restRemaining == 0) return;
    setState(() {
      _restRemaining = 0;
      _advanceAfterRest();
    });
    if (_finished) unawaited(_finish());
  }

  Future<void> _notifyRestFinished() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      if (!(preferences.getBool('miau_notifications_enabled') ?? false)) {
        return;
      }
      await _restNotificationChannel.invokeMethod<void>('showRestFinished');
    } on PlatformException {
      // Notification failure must not interrupt the workout.
    } on MissingPluginException {
      // Keep workout progression working if native notification support is absent.
    }
  }

  Future<void> _finish() async {
    if (_finishing) return;
    _finishing = true;
    _clock?.cancel();
    await widget.store.addRecord(
      WorkoutRecord(
        name: _workout.name,
        date: _started,
        minutes: _durationMinutes,
      ),
    );
    await _sessionOverlay;
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: Colors.white,
        title: const Text('Treino concluído! 🎉'),
        content: Text(
          'Você concluiu ${_workout.name} em $_durationMinutes min. Mandou bem!',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Feito'),
          ),
        ],
      ),
    );
    if (mounted) Navigator.pop(context);
  }

  String get _time {
    final minutes = (_elapsed ~/ 60).toString().padLeft(2, '0');
    final seconds = (_elapsed % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  @override
  Widget build(BuildContext context) {
    if (_workout.exercises.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Treino')),
        body: const Center(child: Text('Adicione um exercício para começar.')),
      );
    }
    final exercise = _exercise;
    final weight = exercise.weight;
    final reps = exercise.reps;
    return Scaffold(
      appBar: AppBar(
        backgroundColor: _pink,
        foregroundColor: Colors.white,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              _workout.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            Text(_time, style: const TextStyle(fontSize: 12)),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Finalizar treino',
            onPressed: () => _confirmFinish(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(18),
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    'Exercício ${_exerciseIndex + 1} de ${_workout.exercises.length}',
                    style: TextStyle(
                      color: _ink.withValues(alpha: 0.6),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    '${(_completed.fold<int>(0, (a, b) => a + b))} séries feitas',
                    textAlign: TextAlign.end,
                    style: const TextStyle(
                      color: _pink,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(9),
              child: LinearProgressIndicator(
                value:
                    (_exerciseIndex + _done / exercise.sets) /
                    _workout.exercises.length,
                minHeight: 8,
                color: _pink,
                backgroundColor: _softPink,
              ),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.fromLTRB(19, 22, 19, 19),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(26),
                border: Border.all(color: _softPink),
              ),
              child: Column(
                children: [
                  Text(
                    exercise.name,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 23,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    exercise.focus,
                    style: TextStyle(color: _ink.withValues(alpha: 0.6)),
                  ),
                  const SizedBox(height: 18),
                  Container(
                    width: 132,
                    height: 132,
                    decoration: const BoxDecoration(
                      color: _softPink,
                      shape: BoxShape.circle,
                    ),
                    child: const Center(
                      child: MiauIcon(
                        Icons.fitness_center_rounded,
                        size: 72,
                        color: _pink,
                      ),
                    ),
                  ),
                  const SizedBox(height: 19),
                  Wrap(
                    spacing: 9,
                    runSpacing: 8,
                    alignment: WrapAlignment.center,
                    children: List.generate(
                      exercise.sets,
                      (index) => Container(
                        width: 38,
                        height: 38,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: _setIndicatorColor(index),
                          shape: BoxShape.circle,
                        ),
                        child: Text(
                          '${index + 1}',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            color: _setNumberColor(index),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      Expanded(
                        child: _SessionValue(
                          label: 'Repetições',
                          value: '$reps',
                          onMinus: reps > 1
                              ? () => _updateCurrentExercise(reps: reps - 1)
                              : null,
                          onPlus: () => _updateCurrentExercise(reps: reps + 1),
                        ),
                      ),
                      Container(width: 1, height: 54, color: _softPink),
                      Expanded(
                        child: _SessionValue(
                          label: 'Carga',
                          value: _weightText(weight),
                          suffix: 'kg',
                          onMinus: weight >= 1
                              ? () => _updateCurrentExercise(weight: weight - 1)
                              : null,
                          onPlus: () =>
                              _updateCurrentExercise(weight: weight + 1),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'Descanso: ${exercise.restSeconds}s',
                    style: TextStyle(
                      color: _ink.withValues(alpha: 0.65),
                      fontSize: 13,
                    ),
                  ),
                ],
              ),
            ),
            if (_restRemaining > 0) ...[
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(17),
                decoration: BoxDecoration(
                  color: const Color(0xFFEAF8ED),
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.timer_outlined, color: Color(0xFF42A85A)),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Respira. Próxima série em $_restRemaining s',
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF28743A),
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: _skipRest,
                      child: const Text('Pular'),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 17),
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 54),
              child: FilledButton.icon(
                onPressed: _restRemaining > 0 ? _skipRest : _markSet,
                icon: Icon(
                  _restRemaining > 0
                      ? Icons.fast_forward_rounded
                      : Icons.check_rounded,
                ),
                label: Text(_primaryActionLabel),
              ),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _editCurrentWorkout,
              icon: const Icon(Icons.tune_rounded),
              label: const Text('Ajustar treino'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _confirmFinish(BuildContext context) async {
    if (_finishing) return;
    final confirmation = showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Encerrar treino?'),
        content: const Text(
          'O treino será salvo no seu histórico com o tempo decorrido.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Continuar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Encerrar'),
          ),
        ],
      ),
    );
    _sessionOverlay = confirmation;
    final finish = await confirmation;
    _sessionOverlay = null;
    if (finish == true && mounted && !_finishing) {
      _finishing = true;
      _clock?.cancel();
      await widget.store.addRecord(
        WorkoutRecord(
          name: _workout.name,
          date: _started,
          minutes: _durationMinutes,
        ),
      );
      if (!mounted) return;
      Navigator.pop(this.context);
    }
  }
}

class _SessionValue extends StatelessWidget {
  const _SessionValue({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    this.suffix = '',
  });
  final String label;
  final String value;
  final String suffix;
  final VoidCallback? onMinus;
  final VoidCallback onPlus;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      Text(
        suffix.isEmpty ? value : '$value $suffix',
        textAlign: TextAlign.center,
        style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 19),
      ),
      Text(
        label,
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 12, color: _ink.withValues(alpha: 0.62)),
      ),
      Wrap(
        alignment: WrapAlignment.center,
        children: [
          IconButton(
            tooltip: 'Diminuir $label',
            onPressed: onMinus,
            icon: const Icon(Icons.remove_circle_outline_rounded),
            color: _pink,
          ),
          IconButton(
            tooltip: 'Aumentar $label',
            onPressed: onPlus,
            icon: const Icon(Icons.add_circle_outline_rounded),
            color: _pink,
          ),
        ],
      ),
    ],
  );
}

String _weightText(double value) => value == value.roundToDouble()
    ? value.toInt().toString()
    : value.toStringAsFixed(1);
