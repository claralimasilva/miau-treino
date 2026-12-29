import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, visibleForTesting;
import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart';
import 'package:intl/date_symbol_data_local.dart';

import 'active_session.dart';
import 'miau_icon.dart';
import 'models.dart';
import 'platform_support.dart';
import 'pwa_install.dart';
import 'pwa_update.dart';
import 'exercise_illustration.dart';
import 'achievements_screen.dart';
import 'training_store.dart';
import 'training_theme.dart';
import 'training_browser_theme.dart';
import 'whats_new.dart';
import 'reports_screen.dart';
import 'performed_set_history.dart';
import 'performed_set_widgets.dart';
import 'share_workout_card.dart';
import 'app_settings.dart';
import 'fitness_screen.dart';
import 'fitness_background.dart';
import 'data_backup.dart';
import 'cloud_panel.dart';
import 'cloud_auto.dart';
import 'cloud_client.dart' show CloudFailure;
import 'gymiau_screen.dart';
import 'gymiau_notices.dart';
import 'gymiau_client.dart';
import 'gymiau_feed.dart';
import 'gymiau_notice_route.dart';
import 'gymiau_system_notices.dart';
import 'gymiau_invite.dart';
import 'exercise_picker.dart';
import 'workout_rating.dart';
import 'web_rest.dart';
import 'active_workout_indicator.dart';
import 'web_push.dart';
import 'update_dialog.dart';
import 'training_welcome.dart';
import 'training_oauth_flow.dart';
import 'workout_media.dart';
import 'settings_chevron.dart';
import 'workout_media_guide.dart';
import 'workout_screen_awake.dart';
import 'weather_controller.dart';
import 'weather_header.dart';

// Test the real route and Settings entry point with a synthetic media session.
@visibleForTesting
WorkoutMediaController Function()? workoutMediaControllerOverride;

// Exercise the Android status channel in widget tests running on Linux.
@visibleForTesting
bool? workoutNotificationSupportOverride;

WorkoutMediaController? _newWorkoutMediaController() =>
    workoutMediaControllerOverride?.call() ??
    (isAndroidPlatform ? WorkoutMediaController() : null);

const _appInfoChannel = MethodChannel('miau_treino/app_info');
const _restNotificationChannel = MethodChannel(
  'com.clara.miautreino/workout_notifications',
);

Future<void> _sendRestCommand(
  String method,
  Map<String, Object> arguments,
) async {
  try {
    await _restNotificationChannel.invokeMethod<void>(method, arguments);
  } on PlatformException {
    // Notification failure must not interrupt the workout.
  } on MissingPluginException {
    // Native notification support is optional on other platforms.
  }
}

Future<void> _cancelRestAlarm(String id) =>
    _sendRestCommand('cancelRestFinished', {'id': id});

@pragma('vm:entry-point')
Future<void> fitnessBackgroundMain() async {
  WidgetsFlutterBinding.ensureInitialized();
  await runFitnessBackground();
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initializeTrainingOAuth();
  await initializeDateFormatting('pt_BR');
  runApp(const MiauTreinoApp());
}

class MiauTreinoApp extends StatefulWidget {
  const MiauTreinoApp({super.key});

  @override
  State<MiauTreinoApp> createState() => _MiauTreinoAppState();
}

class _MiauTreinoAppState extends State<MiauTreinoApp> {
  final _store = TrainingStore();
  final _weather = WeatherController();
  late Future<void> _ready = _loadApp();
  TrainingPalette _palette = TrainingPalette.original;
  ThemeMode _mode = ThemeMode.system;
  ExerciseIllustrationStyle _exerciseIllustrations =
      ExerciseIllustrationStyle.avaliacoes;

  Future<void> _loadApp() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) {
      setState(() {
        _palette = TrainingPalette.values.firstWhere(
          (value) => value.name == prefs.getString('miau_palette'),
          orElse: () => TrainingPalette.original,
        );
        _mode = ThemeMode.values.firstWhere(
          (value) => value.name == prefs.getString('theme_mode'),
          orElse: () => ThemeMode.system,
        );
        _exerciseIllustrations = ExerciseIllustrationStyle.fromPreference(
          prefs.getString(exerciseIllustrationStylePreferenceKey),
        );
      });
    }
    await _store.load();
    try {
      await AppSettings().initializeWebAttendance();
    } catch (_) {
      // A local settings failure cannot block opening the app.
    }
    unawaited(_weather.initialize());
  }

  Future<void> _changeAppearance({
    TrainingPalette? palette,
    ThemeMode? mode,
    ExerciseIllustrationStyle? exerciseIllustrations,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (palette != null &&
        !await prefs.setString('miau_palette', palette.name)) {
      throw StateError('Não foi possível salvar a paleta.');
    }
    if (mode != null && !await prefs.setString('theme_mode', mode.name)) {
      throw StateError('Não foi possível salvar o modo.');
    }
    if (exerciseIllustrations != null &&
        !await prefs.setString(
          exerciseIllustrationStylePreferenceKey,
          exerciseIllustrations.name,
        )) {
      throw StateError('Não foi possível salvar as ilustrações.');
    }
    if (!mounted) return;
    setState(() {
      _exerciseIllustrations = exerciseIllustrations ?? _exerciseIllustrations;
      _palette = palette ?? _palette;
      _mode = mode ?? _mode;
    });
  }

  @override
  void dispose() {
    _weather.dispose();
    _store.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Miau Treino',
    debugShowCheckedModeBanner: false,
    theme: trainingTheme(Brightness.light, palette: _palette),
    darkTheme: trainingTheme(Brightness.dark, palette: _palette),
    themeMode: _mode,
    builder: (context, child) {
      final theme = Theme.of(context);
      updateTrainingBrowserTheme(
        theme.scaffoldBackgroundColor,
        theme.brightness,
      );
      return WeatherScope(
        controller: _weather,
        child: ExerciseIllustrationScope(
          style: _exerciseIllustrations,
          child: child ?? const SizedBox.shrink(),
        ),
      );
    },
    // ignore: deprecated_member_use
    localizationsDelegates: GlobalMaterialLocalizations.delegates,
    supportedLocales: const [Locale('pt', 'BR')],
    home: FutureBuilder<void>(
      future: _ready,
      builder: (context, snapshot) {
        if (snapshot.connectionState != ConnectionState.done) {
          return const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          );
        }
        if (snapshot.hasError) {
          return Scaffold(
            body: Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text(
                      'Não foi possível carregar os dados locais. Nenhum dado será substituído. Tente novamente.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: () => setState(() => _ready = _store.load()),
                      child: const Text('Tentar novamente'),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        return HomeShell(store: _store);
      },
    ),
  );
}

Future<void> _editGender(BuildContext context, TrainingStore store) async {
  final selected = await showDialog<GenderPreference>(
    context: context,
    builder: (dialogContext) => SimpleDialog(
      title: const Text('Como você se identifica?'),
      children: [
        for (final option in GenderPreference.values)
          SimpleDialogOption(
            onPressed: () => Navigator.pop(dialogContext, option),
            child: Text(option.label),
          ),
      ],
    ),
  );
  if (context.mounted && (selected != null || store.shouldAskForGender)) {
    await store.saveGender(selected ?? GenderPreference.undefined);
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({required this.store, super.key});
  final TrainingStore store;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  static const _gymiauInviteChannel = MethodChannel(
    'com.clara.miautreino/gymiau_invites',
  );
  static const _gymiauNoticeChannel = MethodChannel(
    'com.clara.miautreino/gymiau_notifications',
  );
  bool _gymiauRouteReady = false;
  bool _gymiauRouteBusy = false;
  bool _gymiauRouteQueued = false;
  final _sessionClock = ValueNotifier<DateTime?>(null);
  _SessionScreen Function(bool visible)? _session;

  void _attachSession({
    required Workout workout,
    required ActiveSession? resume,
    required WeeklyPlanSnapshot? plan,
    required bool openExercise,
    required bool initialVisible,
  }) {
    final key = UniqueKey();
    _sessionClock.value = null;
    setState(() {
      _sessionVisible = initialVisible;
      _session = (visible) => _SessionScreen(
        key: key,
        store: widget.store,
        workout: workout,
        resume: resume,
        weeklyPlan: plan,
        openExercise: openExercise,
        visible: visible,
        onMinimize: _minimizeSession,
        onClose: _closeSession,
        onReveal: _showSession,
        clockUpdates: _sessionClock,
      );
    });
  }

  bool _sessionVisible = false;

  void _showSession() {
    if (mounted && !_sessionVisible) setState(() => _sessionVisible = true);
  }

  void _minimizeSession() {
    if (mounted) setState(() => _sessionVisible = false);
  }

  void _closeSession() {
    if (!mounted) return;
    setState(() {
      _sessionVisible = false;
      _session = null;
    });
    final store = widget.store;
    // Dispose the old channel handler and clock before allowing a new owner.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      store.workoutRouteActive = false;
    });
  }

  void _resumeSession() {
    if (_session != null) {
      _showSession();
      return;
    }
    final saved = widget.store.activeSession;
    if (saved != null) {
      unawaited(
        _startWorkout(
          context,
          widget.store,
          saved.workout,
          resume: saved,
          openExercise: kIsWeb,
          home: this,
        ),
      );
    }
  }

  int _tab = 0;
  bool _gymiauVisited = false;
  String? _gymiauInvite;
  Timer? _cloudTimer;
  Timer? _gymiauNoticeTimer;
  bool _checkingGymiauNotices = false;
  AppLifecycleListener? _gymiauInviteLifecycle;
  bool _checkingUpdates = false;
  Map<String, dynamic>? _pendingUpdate;

  Future<void> _checkUpdatesWhenIdle() async {
    bool idle() =>
        mounted &&
        isAndroidPlatform &&
        _tab == 0 &&
        !widget.store.workoutActive &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
        ModalRoute.of(context)?.isCurrent == true;
    if (_checkingUpdates || !idle()) return;
    _checkingUpdates = true;
    try {
      final settings = AppSettings();
      _pendingUpdate ??= await settings.checkForUpdatesIfEnabled();
      if (idle() && _pendingUpdate != null) {
        final release = _pendingUpdate!;
        final enabled = (await settings.load()).automaticUpdatesEnabled;
        if (!mounted) return;
        if (!enabled) {
          _pendingUpdate = null;
          return;
        }
        if (!idle()) return;
        _pendingUpdate = null;
        await showUpdateDialog(context, settings, release);
      }
    } catch (_) {
      // Preferences or network failures must not interrupt the current screen.
    } finally {
      _checkingUpdates = false;
    }
  }

  void _syncCloud() {
    if (!mounted ||
        widget.store.workoutActive ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    unawaited(
      automaticTrainingSync(
        widget.store,
        () =>
            mounted &&
            _tab == 0 &&
            WidgetsBinding.instance.lifecycleState ==
                AppLifecycleState.resumed &&
            ModalRoute.of(context)?.isCurrent == true,
      ),
    );
  }

  bool get _canCheckGymiauNotices =>
      mounted &&
      gymiauSystemNotices.supported &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _onGymiauAppState(AppLifecycleState state) {
    _gymiauNoticeTimer?.cancel();
    _gymiauNoticeTimer = null;
    if (state != AppLifecycleState.resumed || !gymiauSystemNotices.supported) {
      return;
    }
    unawaited(_checkGymiauNotices());
    // Android delivery uses the authenticated foreground session only.
    // Never leave an app timer running when the app goes to the background.
    _gymiauNoticeTimer = Timer.periodic(const Duration(minutes: 2), (_) {
      unawaited(_checkGymiauNotices());
    });
  }

  Future<void> _checkGymiauNotices() async {
    if (_checkingGymiauNotices ||
        !_canCheckGymiauNotices ||
        trainingCloudBusy ||
        widget.store.cloudApplying) {
      return;
    }
    _checkingGymiauNotices = true;
    try {
      final cloud = trainingCloudClient;
      await cloud.readSession();
      final user = cloud.userId;
      if (user == null || !_canCheckGymiauNotices) return;
      bool current() => _canCheckGymiauNotices && cloud.userId == user;
      final enabled = await gymiauSystemNotices.isEnabled(user);
      if (!enabled || !current()) return;
      final permission = await gymiauSystemNotices.permissionAvailable();
      if (!permission || !current()) return;
      final noticeClient = GymiauNoticeClient(cloud);
      unawaited(
        gymiauSystemNotices.syncPush(
          user: user,
          isCurrent: current,
          register: (device, token) =>
              noticeClient.setAndroidPush(user, device, token),
        ),
      );
      final notices = await noticeClient.list(user);
      if (!current()) return;
      await gymiauSystemNotices.observe(
        user: user,
        isCurrent: current,
        notices: notices.map((notice) => notice.toJson()),
      );
    } catch (_) {
      // An unavailable inbox must not affect the timer, navigation, or rest.
    } finally {
      _checkingGymiauNotices = false;
    }
  }

  Future<void> _openGymiauNoticeFromSystem() async {
    if (!mounted || !_gymiauRouteReady) return;
    if (_gymiauRouteBusy) {
      _gymiauRouteQueued = true;
      return;
    }
    _gymiauRouteBusy = true;
    try {
      final raw = kIsWeb
          ? await takeWebGymiauNotice()
          : isAndroidPlatform
          ? await _gymiauNoticeChannel.invokeMapMethod<String, dynamic>(
              'takeGymiauNotice',
            )
          : null;
      final route = GymiauNoticeRoute.parse(raw);
      if (!mounted || route == null) return;
      final cloud = trainingCloudClient;
      await cloud.readSession();
      if (!mounted || cloud.userId != route.owner) return;
      setState(() => _tab = 2);
      try {
        final notices = GymiauNoticeClient(cloud);
        final groupId = await notices.resolveGroup(route.owner, route.notice);
        if (!mounted || cloud.userId != route.owner) return;
        if (groupId == null) {
          throw const CloudFailure('Aviso indisponível.');
        }
        final groups = await GymiauClient(cloud).load(route.owner);
        if (!mounted || cloud.userId != route.owner) return;
        final group = groups.groups.where((g) => g.id == groupId).firstOrNull;
        if (group == null) throw const CloudFailure('Grupo indisponível.');
        try {
          await notices.markRead(route.owner, route.notice);
        } catch (_) {
          // The authorized group can still open if marking the notice fails.
        }
        if (!mounted || cloud.userId != route.owner) return;
        unawaited(
          Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (_) =>
                  GymiauFeed(user: route.owner, group: group, cloud: cloud),
            ),
          ),
        );
      } catch (_) {
        if (!mounted || cloud.userId != route.owner) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'O aviso ou grupo não está mais disponível. Confira o sino do GymCats.',
            ),
          ),
        );
      }
    } on PlatformException {
      // System navigation is optional.
    } on MissingPluginException {
      // System navigation is optional.
    } catch (_) {
      // A signed-out or temporarily unavailable session must not open a group.
    } finally {
      _gymiauRouteBusy = false;
      if (mounted && _gymiauRouteQueued) {
        _gymiauRouteQueued = false;
        unawaited(_openGymiauNoticeFromSystem());
      }
    }
  }

  Future<void> _readNativeGymiauInvite() async {
    try {
      final raw = await _gymiauInviteChannel.invokeMethod<String>(
        'takeGymiauInvite',
      );
      final code = raw == null ? null : GymiauInvite.parse(raw);
      if (!mounted || code == null) return;
      setState(() {
        _gymiauInvite = code;
        if (!_sessionVisible && ModalRoute.of(context)?.isCurrent == true) {
          _tab = 2;
        }
      });
    } on PlatformException {
      // The invitation can still be pasted manually.
    } on MissingPluginException {
      // Native channel is unavailable on test hosts.
    }
  }

  @override
  void dispose() {
    _sessionClock.dispose();
    if (_session != null) widget.store.workoutRouteActive = false;
    _cloudTimer?.cancel();
    _gymiauNoticeTimer?.cancel();
    _gymiauInviteLifecycle?.dispose();
    if (isAndroidPlatform) {
      _gymiauInviteChannel.setMethodCallHandler(null);
      _gymiauNoticeChannel.setMethodCallHandler(null);
    }
    setWebGymiauNoticeListener(null);
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (kIsWeb) {
      _gymiauInvite = GymiauInvite.parse(Uri.base.toString());
      if (_gymiauInvite != null) _tab = 2;
    }
    _cloudTimer = Timer.periodic(const Duration(minutes: 5), (_) {
      _syncCloud();
      unawaited(_checkUpdatesWhenIdle());
    });
    if (isAndroidPlatform) {
      _gymiauInviteLifecycle = AppLifecycleListener(
        onResume: () {
          unawaited(_readNativeGymiauInvite());
          unawaited(_openGymiauNoticeFromSystem());
        },
        onStateChange: _onGymiauAppState,
      );
      _gymiauNoticeChannel.setMethodCallHandler((call) async {
        if (mounted && call.method == 'gymiauNoticeAvailable') {
          await _openGymiauNoticeFromSystem();
        }
      });
      _gymiauInviteChannel.setMethodCallHandler((call) async {
        if (mounted && call.method == 'gymiauInviteAvailable') {
          await _readNativeGymiauInvite();
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        unawaited(_readNativeGymiauInvite());
        if (WidgetsBinding.instance.lifecycleState case final state?) {
          _onGymiauAppState(state);
        }
      });
    }
    setWebGymiauNoticeListener(() => unawaited(_openGymiauNoticeFromSystem()));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(
          _runStartup().whenComplete(() {
            if (!mounted) return;
            _gymiauRouteReady = true;
            unawaited(_openGymiauNoticeFromSystem());
            _syncCloud();
          }),
        );
      }
    });
  }

  Future<void> _runStartup() async {
    if (!mounted) return;
    final session = widget.store.activeSession;
    if (session != null) {
      if (kIsWeb) {
        await _startWorkout(
          context,
          widget.store,
          session.workout,
          resume: session,
          openExercise: true,
          home: this,
          initialVisible: false,
        );
        if (!mounted) return;
      } else {
        // Session recovery must not wait for a native permission dialog.
        final resumed = await _offerResume(session);
        if (!mounted) return;
        if (resumed) {
          if (!widget.store.shouldAskForName) {
            unawaited(AppSettings().requestNotificationPermissionAtStartup());
          }
          return;
        }
      }
    }
    if (widget.store.loadSkippedData) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          duration: Duration(seconds: 8),
          content: Text(
            'Parte dos dados salvos não pôde ser lida. Uma cópia foi guardada no aparelho.',
          ),
        ),
      );
    }
    if (widget.store.shouldAskForName) {
      await Navigator.of(context).push<void>(
        MaterialPageRoute<void>(
          builder: (_) => TrainingWelcomeScreen(store: widget.store),
        ),
      );
      // No additional setup or automatic update dialog after first use.
      return;
    }
    if (!mounted || kIsWeb) return;
    await AppSettings().requestNotificationPermissionAtStartup();
    if (!mounted) return;
    await _checkUpdatesWhenIdle();
  }

  /// Offers to continue a workout interrupted by the app being closed.
  /// Returns true when the session was resumed.
  Future<bool> _offerResume(ActiveSession session) async {
    final time = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(session.started));
    final resume = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => AlertDialog(
        icon: const MiauIcon(Icons.fitness_center_rounded, size: 46),
        title: const Text('Treino em andamento'),
        content: Text(
          '${session.workout.name} começou às $time e não foi encerrado. '
          'Quer continuar de onde parou?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Agora não'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Descartar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Continuar treino'),
          ),
        ],
      ),
    );
    if (!mounted) return false;
    if (resume == null) {
      await _startWorkout(
        context,
        widget.store,
        session.workout,
        resume: session,
        home: this,
        initialVisible: false,
      );
      return true;
    }
    if (!resume) {
      if (session.restNotificationId case final id?) {
        unawaited(_cancelRestAlarm(id));
      }
      try {
        await widget.store.clearActiveSession();
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Não foi possível descartar a sessão. Reabra o app para tentar novamente.',
              ),
            ),
          );
        }
        return true;
      }
      return false;
    }
    unawaited(
      _startWorkout(
        context,
        widget.store,
        session.workout,
        resume: session,
        home: this,
      ),
    );
    return true;
  }

  Future<void> _openReminderAccount() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(
          appBar: AppBar(title: const Text('Conta Miau')),
          body: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 520),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    CloudPanel(
                      store: widget.store,
                      authOnly: true,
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
  }

  void _restartAfterReset() {
    setState(() {
      _tab = 0;
      _gymiauVisited = false;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_runStartup());
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_tab == 2) _gymiauVisited = true;
    final pages = [
      _TodayScreen(
        store: widget.store,
        onTrainings: () => setState(() => _tab = 1),
        onOpenAccount: _openReminderAccount,
        onOpenReminderSettings: () => setState(() => _tab = 4),
      ),
      _TrainingsScreen(store: widget.store),
      const SizedBox.shrink(),
      _HistoryScreen(store: widget.store),
      _SettingsScreen(store: widget.store, onReset: _restartAfterReset),
    ];
    final reduceMotion = MediaQuery.of(context).disableAnimations;
    final session = _session;
    return Stack(
      fit: StackFit.expand,
      children: [
        Offstage(
          offstage: _sessionVisible,
          child: ExcludeFocus(
            excluding: _sessionVisible,
            child: TickerMode(
              enabled: !_sessionVisible,
              child: _buildHome(pages, reduceMotion),
            ),
          ),
        ),
        if (session != null)
          Offstage(
            offstage: !_sessionVisible,
            child: ExcludeFocus(
              excluding: !_sessionVisible,
              child: TickerMode(
                enabled: _sessionVisible,
                child: session(_sessionVisible),
              ),
            ),
          ),
      ],
    );
  }

  Widget _buildHome(List<Widget> pages, bool reduceMotion) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: context.workoutHeader,
        foregroundColor: Colors.white,
        centerTitle: true,
        title: Image.asset(
          'assets/images/miau-treino-logo.webp',
          height: 42,
          fit: BoxFit.contain,
          semanticLabel: 'Miau Treino',
        ),
      ),
      body: SafeArea(
        top: false,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 840),
            child: SizedBox.expand(
              child: ListenableBuilder(
                listenable: widget.store,
                builder: (context, _) => AbsorbPointer(
                  absorbing: widget.store.cloudApplying,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      AnimatedSwitcher(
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
                        child: KeyedSubtree(
                          key: ValueKey(_tab),
                          child: pages[_tab],
                        ),
                      ),
                      if (_gymiauVisited)
                        Offstage(
                          offstage: _tab != 2,
                          child: ExcludeFocus(
                            excluding: _tab != 2,
                            child: TickerMode(
                              enabled: _tab == 2,
                              child: GymiauScreen(
                                store: widget.store,
                                active: !_sessionVisible && _tab == 2,
                                invite: _gymiauInvite,
                                onInviteUsed: (code) {
                                  if (mounted && _gymiauInvite == code) {
                                    setState(() => _gymiauInvite = null);
                                  }
                                },
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
      bottomNavigationBar: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!_sessionVisible)
            ListenableBuilder(
              listenable: widget.store,
              builder: (context, _) {
                final saved = widget.store.activeSession;
                if (saved == null) return const SizedBox.shrink();
                return ActiveWorkoutIndicator(
                  session: saved,
                  clockUpdates: _sessionClock,
                  onResume: _resumeSession,
                );
              },
            ),
          _navigationBar(),
        ],
      ),
    );
  }

  Widget _navigationBar() => NavigationBar(
    selectedIndex: _tab,
    onDestinationSelected: (value) {
      if (!widget.store.cloudApplying) setState(() => _tab = value);
    },
    labelBehavior:
        (kIsWeb && MediaQuery.sizeOf(context).width < 360) ||
            MediaQuery.textScalerOf(context).scale(12) > 18
        ? NavigationDestinationLabelBehavior.onlyShowSelected
        : NavigationDestinationLabelBehavior.alwaysShow,
    destinations: const [
      NavigationDestination(
        icon: MiauIcon.navigation(Icons.pets_rounded),
        selectedIcon: MiauIcon.navigation(Icons.pets_rounded, selected: true),
        label: 'Hoje',
      ),
      NavigationDestination(
        icon: MiauIcon.navigation(Icons.fitness_center_rounded),
        selectedIcon: MiauIcon.navigation(
          Icons.fitness_center_rounded,
          selected: true,
        ),
        label: 'Treinos',
      ),
      NavigationDestination(
        icon: MiauIcon.navigation(Icons.groups_rounded),
        selectedIcon: MiauIcon.navigation(Icons.groups_rounded, selected: true),
        label: 'GymCats',
      ),
      NavigationDestination(
        icon: MiauIcon.navigation(Icons.calendar_month_rounded),
        selectedIcon: MiauIcon.navigation(
          Icons.calendar_month_rounded,
          selected: true,
        ),
        label: 'Histórico',
      ),
      NavigationDestination(
        icon: MiauIcon.navigation(Icons.tune_rounded),
        selectedIcon: MiauIcon.navigation(Icons.tune_rounded, selected: true),
        label: 'Ajustes',
      ),
    ],
  );
}

class _TodayScreen extends StatelessWidget {
  const _TodayScreen({
    required this.store,
    required this.onTrainings,
    required this.onOpenAccount,
    required this.onOpenReminderSettings,
  });
  final TrainingStore store;
  final VoidCallback onTrainings;
  final VoidCallback onOpenAccount;
  final VoidCallback onOpenReminderSettings;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) {
      final data = store.data;
      final workout = data.nextWorkout;
      final now = DateTime.now();
      final doneToday = data.history
          .where((item) => DateUtils.isSameDay(item.date.toLocal(), now))
          .length;
      return ListView(
        padding: const EdgeInsets.fromLTRB(18, 18, 18, 24),
        children: [
          Text(
            _greeting(store.userName),
            style: Theme.of(context).textTheme.headlineSmall?.copyWith(
              fontFamilyFallback: const ['Noto Color Emoji'],
            ),
          ),
          const SizedBox(height: 4),
          Text(
            DateFormat("EEEE, d 'de' MMMM", 'pt_BR').format(now),
            style: TextStyle(color: context.workoutInk.withValues(alpha: 0.62)),
          ),
          const WeatherHeader(),
          PwaUpdateNotice(store: store),
          const PwaInstallNotice(),
          if (kIsWeb)
            WebReminderNotice(
              onOpenAccount: onOpenAccount,
              onOpenReminderSettings: onOpenReminderSettings,
            ),
          const SizedBox(height: 12),
          if (workout == null)
            _InfoCard(
              icon: Icons.fitness_center_rounded,
              title: 'Sua próxima ficha começa aqui',
              message: 'Crie um treino para acompanhar suas séries e cargas.',
              action: 'Ver treinos',
              onTap: onTrainings,
            )
          else
            _HeroWorkoutCard(
              workout: workout,
              onStart: () => _startWorkout(context, store, workout),
              onPreview: () => _showWorkoutSheet(context, store, workout),
              onAll: onTrainings,
            ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final singleColumn =
                  constraints.maxWidth <
                  MediaQuery.textScalerOf(context).scale(150) * 2 + 12;
              final cards = <Widget>[
                _MetricCard(
                  icon: Icons.local_fire_department_rounded,
                  title: '$doneToday',
                  subtitle: 'treinos hoje',
                  color: const Color(0xFFFFA747),
                ),
                _MetricCard(
                  icon: Icons.sports_gymnastics_rounded,
                  title: '${data.history.length}',
                  subtitle: 'treinos feitos',
                  color: context.workoutPrimary,
                ),
              ];
              final width = singleColumn
                  ? constraints.maxWidth
                  : (constraints.maxWidth - 12) / 2;
              return Wrap(
                spacing: 12,
                runSpacing: 10,
                children: [
                  for (final card in cards) SizedBox(width: width, child: card),
                ],
              );
            },
          ),
          const SizedBox(height: 16),
          Card(
            child: ListTile(
              leading: const Icon(Icons.emoji_events_rounded),
              title: const Text('Conquistas'),
              subtitle: const Text('Veja suas medalhas e seu progresso'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => AchievementsScreen(store: store),
                ),
              ),
            ),
          ),
          const SizedBox(height: 18),
          const _SectionTitle(
            title: 'Lembrete da mensalidade',
            caption: 'Só para você não esquecer',
          ),
          const SizedBox(height: 10),
          _PaymentCard(
            data: data,
            onEdit: () => _showPaymentEditor(context, store),
            onPaid: () => _confirmPayment(context, store),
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
    required this.onPreview,
    required this.onAll,
  });
  final Workout workout;
  final VoidCallback onStart;
  final VoidCallback onPreview;
  final VoidCallback onAll;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        colors: [
          context.workoutHeader,
          Color.alphaBlend(
            Colors.black.withValues(alpha: .18),
            context.workoutHeader,
          ),
        ],
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
      ),
      borderRadius: BorderRadius.circular(26),
      boxShadow: [
        BoxShadow(
          color: context.workoutHeader.withValues(alpha: 0.2),
          blurRadius: 18,
          offset: const Offset(0, 8),
        ),
      ],
    ),
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(26),
        onTap: onPreview,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: _buildContents(context),
        ),
      ),
    ),
  );

  Widget _buildContents(BuildContext context) => Column(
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
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.9)),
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
              onPressed: workout.exercises.isEmpty ? null : onStart,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('Começar treino'),
              style: FilledButton.styleFrom(
                backgroundColor: context.workoutStartBackground,
                foregroundColor: context.workoutStartInk,
                minimumSize: const Size(48, 48),
                padding: const EdgeInsets.symmetric(vertical: 13),
              ),
            ),
          ),
          const SizedBox(width: 8),
          IconButton.filledTonal(
            onPressed: onAll,
            tooltip: 'Ver treinos',
            icon: const Icon(Icons.arrow_forward_rounded),
            style: IconButton.styleFrom(
              backgroundColor: Colors.white.withValues(alpha: 0.18),
              foregroundColor: Colors.white,
              minimumSize: const Size(48, 48),
            ),
          ),
        ],
      ),
    ],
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
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    decoration: BoxDecoration(
      color: context.workoutCard,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: context.workoutTint),
    ),
    child: Row(
      children: [
        Container(
          width: 32,
          height: 32,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.14),
            shape: BoxShape.circle,
          ),
          child: Icon(icon, color: color, size: 18),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Text(
                subtitle,
                style: TextStyle(
                  fontSize: 11,
                  color: context.workoutInk.withValues(alpha: 0.72),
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
    if (kIsWeb) {
      const build = String.fromEnvironment(
        'MIAU_WEB_BUILD',
        defaultValue: 'local',
      );
      return 'web ($build)';
    }
    try {
      final info = await _appInfoChannel.invokeMapMethod<String, dynamic>(
        'getVersion',
      );
      final name = info?['name'] as String?;
      final build = info?['build'] as int?;
      if (name == null || name.isEmpty) return '—';
      return build == null ? name : '$name ($build)';
    } on PlatformException {
      return '—';
    } on MissingPluginException {
      return '—';
    }
  }

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text('Sobre', style: Theme.of(context).textTheme.titleLarge),
      const SizedBox(height: 10),
      Card(
        color: context.workoutCard,
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            children: [
              Image.asset(
                'assets/images/miau-treino-logo.webp',
                height: 42,
                semanticLabel: 'Miau Treino',
              ),
              const SizedBox(height: 8),
              const Text(
                'Miau Treino',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              const Text(
                'Desenvolvido por: Clara Cavalcante',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 4),
              FutureBuilder<String>(
                future: _version(),
                builder: (context, snapshot) => Text(
                  'Versão ${snapshot.data ?? '—'}',
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'github.com/claralimasilva/miau-treino',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 4),
              Text(
                'UIcons by Flaticon · flaticon.com/uicons',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    ],
  );
}

class _PaymentCard extends StatelessWidget {
  const _PaymentCard({
    required this.data,
    required this.onEdit,
    required this.onPaid,
  });
  final TrainingData data;
  final VoidCallback onEdit;
  final VoidCallback onPaid;

  @override
  Widget build(BuildContext context) {
    final due = data.paymentDue;
    if (due == null) {
      return _InfoCard(
        icon: Icons.notifications_active_outlined,
        title: 'Configure o vencimento',
        message:
            'Assim o Miau Treino lembra você de levar o dinheiro da mensalidade.',
        action: 'Adicionar lembrete',
        onTap: onEdit,
      );
    }
    final days = DateUtils.dateOnly(
      due,
    ).difference(DateUtils.dateOnly(DateTime.now())).inDays;
    final message = days < 0
        ? 'A mensalidade venceu há ${days.abs()} ${days.abs() == 1 ? 'dia' : 'dias'}.'
        : days == 0
        ? 'Vence hoje. Não esqueça de levar o dinheiro!'
        : 'Vence em $days ${days == 1 ? 'dia' : 'dias'}. Já deixe separado.';
    final money = data.monthlyAmount > 0
        ? ' · ${NumberFormat.simpleCurrency(locale: 'pt_BR').format(data.monthlyAmount)}'
        : '';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _InfoCard(
          icon: Icons.calendar_month_rounded,
          title: '${DateFormat("d 'de' MMMM", 'pt_BR').format(due)}$money',
          message: message,
          action: 'Editar lembrete',
          onTap: onEdit,
          highlight: days <= 3,
        ),
        const SizedBox(height: 8),
        FilledButton.icon(
          onPressed: onPaid,
          icon: const Icon(Icons.check_rounded),
          label: const Text('Marcar como paga'),
        ),
      ],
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
    color: highlight ? context.workoutAttention : context.workoutCard,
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
              decoration: BoxDecoration(
                color: context.workoutTint,
                shape: BoxShape.circle,
              ),
              child: Icon(icon, color: context.workoutPrimary),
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
                      color: context.workoutInk.withValues(alpha: 0.7),
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    action,
                    style: TextStyle(
                      color: context.workoutPrimary,
                      fontWeight: FontWeight.w800,
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            Icon(Icons.chevron_right_rounded, color: context.workoutPrimary),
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
          style: TextStyle(
            fontSize: 12,
            color: context.workoutInk.withValues(alpha: 0.58),
          ),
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
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 8,
          children: [
            const _SectionTitle(
              title: 'Sua ficha',
              caption: 'Ajuste cada exercício para o seu momento.',
            ),
            FilledButton.icon(
              onPressed: () => _addWorkout(context, store),
              icon: const Icon(Icons.add_rounded),
              label: const Text('Criar treino'),
            ),
          ],
        ),
        const SizedBox(height: 16),
        if (store.data.workouts.isEmpty)
          _InfoCard(
            icon: Icons.fitness_center_rounded,
            title: 'Nenhuma ficha ainda',
            message: 'Crie seu primeiro treino para começar.',
            action: 'Adicionar treino',
            onTap: () => _addWorkout(context, store),
          ),
        ...store.data.workouts.map(
          (workout) => _WorkoutRow(
            workout: workout,
            onPreview: () => _showWorkoutSheet(context, store, workout),
            onStart: () => _startWorkout(context, store, workout),
            onEdit: () => _showWorkoutEditor(context, store, workout),
            onDelete: () =>
                unawaited(_confirmDeleteWorkout(context, store, workout)),
          ),
        ),
      ],
    ),
  );
}

class _WorkoutRow extends StatelessWidget {
  const _WorkoutRow({
    required this.workout,
    required this.onPreview,
    required this.onStart,
    required this.onEdit,
    this.onDelete,
  });
  final Workout workout;
  final VoidCallback onPreview;
  final VoidCallback onStart;
  final VoidCallback onEdit;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    decoration: BoxDecoration(
      color: context.workoutCard,
      borderRadius: BorderRadius.circular(20),
      border: Border.all(color: context.workoutTint),
    ),
    child: Material(
      type: MaterialType.transparency,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: onPreview,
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
                    decoration: BoxDecoration(
                      color: context.workoutTint,
                      shape: BoxShape.circle,
                    ),
                    child: MiauIcon.bare(
                      key: const ValueKey('saved-workout-icon'),
                      Icons.fitness_center_rounded,
                      color: context.workoutPrimary,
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
                          '${workout.exercises.length} ${workout.exercises.length == 1 ? 'exercício' : 'exercícios'}',
                          style: TextStyle(
                            fontSize: 12,
                            color: context.workoutInk.withValues(alpha: 0.72),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    onPressed: onEdit,
                    tooltip: 'Editar exercícios',
                    icon: Icon(
                      Icons.edit_outlined,
                      color: context.workoutPrimary,
                    ),
                  ),
                  if (onDelete != null)
                    PopupMenuButton<String>(
                      tooltip: 'Mais opções',
                      onSelected: (value) {
                        if (value == 'delete') onDelete!();
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem<String>(
                          value: 'delete',
                          child: Row(
                            children: [
                              Icon(
                                Icons.delete_outline_rounded,
                                color: Theme.of(context).colorScheme.error,
                              ),
                              const SizedBox(width: 8),
                              Text(
                                'Excluir treino',
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                ],
              ),
              if (workout.exercises.isNotEmpty) ...[
                const SizedBox(height: 11),
                Text(
                  workout.exercises
                      .map((exercise) => exercise.name)
                      .join('  ·  '),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 13,
                    height: 1.35,
                    color: context.workoutInk.withValues(alpha: 0.82),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: workout.exercises.isEmpty
                    ? OutlinedButton.icon(
                        onPressed: onEdit,
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Adicionar exercício'),
                      )
                    : FilledButton.icon(
                        onPressed: onStart,
                        icon: const Icon(Icons.play_arrow_rounded),
                        label: const Text('Iniciar treino'),
                      ),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

Future<({WorkoutRating? rating})?> _showWorkoutRating(
  BuildContext context, {
  required bool finishing,
}) => showDialog<({WorkoutRating? rating})>(
  context: context,
  builder: (dialogContext) => AlertDialog(
    title: Text(
      finishing
          ? 'Como você se sentiu hoje?'
          : 'Como você se sentiu no treino?',
    ),
    scrollable: true,
    content: Row(
      children: [
        for (final (label, rating) in [
          ('Cansada', WorkoutRating.laser),
          ('Neutra', WorkoutRating.stretch),
          ('Feliz', WorkoutRating.sofa),
        ])
          Expanded(
            child: IconButton(
              tooltip: label,
              onPressed: () => Navigator.pop(dialogContext, (rating: rating)),
              icon: Image.asset(
                'assets/images/gatos/rosto-${rating.energy.index}.webp',
                height: 58,
              ),
            ),
          ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(dialogContext),
        child: Text(finishing ? 'Voltar' : 'Cancelar'),
      ),
      if (finishing)
        TextButton(
          onPressed: () =>
              Navigator.pop(dialogContext, (rating: null as WorkoutRating?)),
          child: const Text('Pular avaliação'),
        ),
    ],
  ),
);

Future<void> _rateHistoryRecord(
  BuildContext context,
  TrainingStore store,
  WorkoutRecord record,
) async {
  final result = await _showWorkoutRating(context, finishing: false);
  final rating = result?.rating;
  if (rating == null || !context.mounted) return;
  try {
    await store.rateRecord(record, rating);
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Não foi possível guardar a avaliação.')),
    );
  }
}

class _HistoryScreen extends StatelessWidget {
  const _HistoryScreen({required this.store});
  final TrainingStore store;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: store,
    builder: (context, _) {
      final history = store.data.history;
      final header = <Widget>[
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
            foregroundColor: context.workoutPrimary,
            side: BorderSide(color: context.workoutPrimary),
            padding: const EdgeInsets.symmetric(vertical: 13),
          ),
        ),
        const SizedBox(height: 12),
        if (history.isEmpty)
          const _InfoCard(
            icon: Icons.event_note_rounded,
            title: 'Seu primeiro treino está esperando',
            message:
                'Quando terminar um treino, ele aparece aqui para você acompanhar sua constância.',
            action: 'Vamos começar?',
          ),
      ];
      return ListView.builder(
        padding: const EdgeInsets.all(18),
        itemCount: header.length + history.length,
        itemBuilder: (context, index) {
          if (index < header.length) return header[index];
          final item = history[index - header.length];
          return Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(15),
            decoration: BoxDecoration(
              color: context.workoutCard,
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: context.workoutTint,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.check_rounded,
                        color: context.workoutPrimary,
                      ),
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
                            ).format(item.date.toLocal()),
                            style: TextStyle(
                              fontSize: 12,
                              color: context.workoutInk.withValues(alpha: 0.62),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (item.rating case final rating?)
                  Row(
                    children: [
                      Image.asset(
                        'assets/images/gatos/pose-${rating.energy.index}.webp',
                        width: 32,
                        height: 32,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(width: 8),
                      Expanded(child: Text(item.ratingLabel(store.gender))),
                    ],
                  )
                else
                  Text(
                    'Sem avaliação',
                    style: TextStyle(
                      color: context.workoutInk.withValues(alpha: 0.62),
                    ),
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () => showPerformedExercises(context, item),
                  icon: const Icon(Icons.list_alt_rounded),
                  label: const Text('Exercícios realizados'),
                ),
                const SizedBox(height: 4),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final duration = Text(
                      '${item.minutes} min',
                      style: TextStyle(
                        color: context.workoutPrimary,
                        fontWeight: FontWeight.w800,
                      ),
                    );
                    final actions = Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.end,
                      children: [
                        IconButton(
                          tooltip: item.rating == null
                              ? 'Avaliar treino'
                              : 'Alterar avaliação',
                          onPressed: () =>
                              _rateHistoryRecord(context, store, item),
                          constraints: const BoxConstraints.tightFor(
                            width: 48,
                            height: 48,
                          ),
                          icon: const Icon(Icons.edit_outlined),
                        ),
                        IconButton(
                          tooltip: 'Compartilhar treino',
                          onPressed: () => showWorkoutShareDialog(
                            context,
                            item,
                            store.gender,
                          ),
                          constraints: const BoxConstraints.tightFor(
                            width: 48,
                            height: 48,
                          ),
                          icon: const Icon(Icons.share_rounded),
                        ),
                        IconButton(
                          tooltip: 'Excluir registro',
                          onPressed: () => unawaited(
                            _confirmDeleteRecord(context, store, item),
                          ),
                          constraints: const BoxConstraints.tightFor(
                            width: 48,
                            height: 48,
                          ),
                          icon: Icon(
                            Icons.delete_outline_rounded,
                            color: Theme.of(context).colorScheme.error,
                          ),
                        ),
                      ],
                    );
                    // 3 alvos de 48 dp, 2 espaços de 8 dp e espaço para
                    // a duração. Em telas estreitas, as ações descem juntas.
                    final minRowWidth =
                        168 + MediaQuery.textScalerOf(context).scale(64);
                    if (constraints.maxWidth < minRowWidth) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          duration,
                          const SizedBox(height: 4),
                          Align(
                            alignment: Alignment.centerRight,
                            child: actions,
                          ),
                        ],
                      );
                    }
                    return Row(
                      children: [
                        Expanded(child: duration),
                        const SizedBox(width: 8),
                        actions,
                      ],
                    );
                  },
                ),
              ],
            ),
          );
        },
      );
    },
  );
}

Future<void> _confirmDeleteWorkout(
  BuildContext context,
  TrainingStore store,
  Workout workout,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Excluir ficha?'),
      content: Text(
        '“${workout.name}” será removida. Os registros antigos do histórico serão mantidos.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Excluir'),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    try {
      await store.deleteWorkout(workout.id);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Não foi possível excluir a ficha. Tente novamente.'),
          ),
        );
      }
    }
  }
}

Future<void> _confirmDeleteRecord(
  BuildContext context,
  TrainingStore store,
  WorkoutRecord record,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Excluir registro?'),
      content: Text('O treino “${record.name}” será removido do histórico.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Excluir'),
        ),
      ],
    ),
  );
  if (confirmed == true) {
    try {
      await store.deleteRecord(record);
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Não foi possível excluir o registro. Tente novamente.',
            ),
          ),
        );
      }
    }
  }
}

class _SettingsScreen extends StatefulWidget {
  const _SettingsScreen({required this.store, required this.onReset});
  final TrainingStore store;
  final VoidCallback onReset;

  @override
  State<_SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<_SettingsScreen>
    with WidgetsBindingObserver {
  final _settings = AppSettings();
  late final WorkoutMediaController? _media;
  bool _loading = true;
  bool _notificationsEnabled = false;
  bool _returningFromNotificationSettings = false;
  bool _needsRestAlarmPermission = false;
  bool _automaticUpdatesEnabled = false;
  int? _reminderTime;
  Set<int> _reminderDays = {1, 2, 3, 4, 5, 6, 7};
  bool _reminderBusy = false;
  bool _busy = false;
  String? _updateMessage;
  String? _currentVersion;

  @override
  void initState() {
    super.initState();
    _media = _newWorkoutMediaController();
    if (_media case final media?) unawaited(media.initialize());
    WidgetsBinding.instance.addObserver(this);
    _loadSettings();
  }

  @override
  void dispose() {
    _media?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (_returningFromNotificationSettings) {
        _returningFromNotificationSettings = false;
        unawaited(_restoreNotificationsFromAndroidSettings());
      } else {
        unawaited(_refreshRestAlarmPermission());
      }
    }
  }

  Future<void> _refreshRestAlarmPermission() async {
    if (kIsWeb || (!_notificationsEnabled && _reminderTime == null)) {
      return;
    }
    final needsPermission = await _settings.needsRestAlarmPermission();
    if (mounted && (_notificationsEnabled || _reminderTime != null)) {
      setState(() => _needsRestAlarmPermission = needsPermission);
    }
  }

  Future<void> _openRestAlarmSettings() async {
    try {
      await _settings.openRestAlarmSettings();
      await _refreshRestAlarmPermission();
    } on PlatformException {
      if (!mounted) return;
      setState(() {
        _updateMessage = 'Não foi possível abrir as configurações de alarmes.';
      });
    }
  }

  Future<void> _loadSettings() async {
    final values = await _settings.load();
    TrainingReminder? reminder;
    try {
      reminder = await _settings.backupReminder();
    } catch (_) {
      // An unavailable schedule does not block the rest of Settings.
    }
    final reminderTime = reminder?.minute;
    final reminderDays = reminder?.days.toSet() ?? <int>{1, 2, 3, 4, 5, 6, 7};
    if (!mounted) return;
    setState(() {
      _reminderDays = reminderDays;
      _notificationsEnabled = values.notificationsEnabled;
      _reminderTime = reminderTime;
      _automaticUpdatesEnabled = values.automaticUpdatesEnabled;
      _loading = false;
    });
    unawaited(_refreshRestAlarmPermission());
  }

  TimeOfDay _asTime(int minute) =>
      TimeOfDay(hour: minute ~/ 60, minute: minute % 60);

  Future<void> _changeReminder(bool enable) async {
    if (_reminderBusy) return;
    setState(() => _reminderBusy = true);
    try {
      int? minute;
      if (enable) {
        final selected = await showTimePicker(
          context: context,
          initialTime: _asTime(_reminderTime ?? 18 * 60),
          helpText: 'HORÁRIO HABITUAL DE TREINO',
        );
        if (!mounted || selected == null) return;
        minute = selected.hour * 60 + selected.minute;
      }
      final accepted = await _settings.configureWorkoutReminder(
        minute,
        days: _reminderDays,
      );
      if (!mounted) return;
      if (accepted) {
        setState(() => _reminderTime = minute);
        await _refreshRestAlarmPermission();
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Permita notificações para ativar o lembrete.'),
          ),
        );
      }
    } on PlatformException {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível alterar o lembrete. Tente novamente.',
          ),
        ),
      );
    } finally {
      if (mounted) setState(() => _reminderBusy = false);
    }
  }

  Future<void> _changeReminderDays(int day, bool selected) async {
    if (_reminderBusy || _reminderTime == null) return;
    final days = {..._reminderDays};
    if (selected) {
      days.add(day);
    } else {
      days.remove(day);
    }
    if (days.isEmpty) return;
    setState(() => _reminderBusy = true);
    try {
      if (await _settings.configureWorkoutReminder(_reminderTime, days: days)) {
        if (mounted) setState(() => _reminderDays = days);
      }
    } on PlatformException {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Não foi possível alterar os dias.')),
        );
      }
    } finally {
      if (mounted) setState(() => _reminderBusy = false);
    }
  }

  Future<void> _openAndroidNotificationSettings({
    bool workoutChannel = false,
  }) async {
    _returningFromNotificationSettings = true;
    try {
      if (workoutChannel) {
        await _settings.openWorkoutNotificationSettings();
      } else {
        await _settings.openAndroidNotificationSettings();
      }
    } catch (_) {
      _returningFromNotificationSettings = false;
      if (!mounted) return;
      setState(() {
        _updateMessage = 'Não foi possível abrir os Ajustes do Android.';
      });
    }
  }

  Future<void> _restoreNotificationsFromAndroidSettings() async {
    try {
      final enabled = await _settings.restoreAndroidNotificationPermission();
      if (!mounted || !enabled) return;
      setState(() {
        _notificationsEnabled = true;
        _updateMessage = null;
      });
      await _refreshRestAlarmPermission();
    } catch (_) {
      // If Android cannot report permission, leave the local choice unchanged.
    }
  }

  Future<void> _toggleNotifications(bool enabled) async {
    setState(() => _busy = true);
    try {
      final accepted = await _settings.setNotificationsEnabled(enabled);
      if (!mounted) return;
      setState(() {
        _notificationsEnabled = accepted;
        _needsRestAlarmPermission = false;
        _updateMessage = enabled && !accepted
            ? (kIsWeb
                  ? 'Não foi possível ativar o som.'
                  : 'Permissão de notificações não concedida. Você pode ativá-la nas configurações do Android.')
            : null;
      });
      unawaited(_refreshRestAlarmPermission());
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

  Future<void> _testWebRestSound() async {
    final played = await playWebRestSound();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          played
              ? 'Som Miau reproduzido.'
              : 'O navegador não permitiu o som. Confira o volume e tente novamente.',
        ),
      ),
    );
  }

  Future<void> _toggleAutomaticUpdates(bool enabled) async {
    await _settings.setAutomaticUpdatesEnabled(enabled);
    if (!mounted) return;
    setState(() {
      _automaticUpdatesEnabled = enabled;
      _updateMessage = null;
    });
  }

  Future<void> _checkForUpdate() async {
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
      if (available) {
        await showUpdateDialog(
          context,
          _settings,
          release,
          startDownload: true,
        );
      }
    } on PlatformException catch (error) {
      if (mounted) {
        final message = switch (error.code) {
          'missing_apk' =>
            'A release mais recente não contém o APK para Android.',
          'rate_limited' =>
            'O serviço de atualizações limitou as consultas. Tente mais tarde ou abra as releases no navegador.',
          'release_unavailable' =>
            'A release está temporariamente indisponível no GitHub.',
          _ =>
            'Não foi possível verificar a atualização. Confira sua conexão e tente novamente.',
        };
        setState(() => _updateMessage = message);
      }
    } catch (_) {
      if (mounted) {
        setState(
          () => _updateMessage =
              'Não foi possível verificar a atualização. Confira sua conexão e tente novamente.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _confirmReset() async {
    final weather = WeatherScope.maybeOf(context);
    if (trainingCloudBusy ||
        widget.store.cloudApplying ||
        widget.store.workoutActive) {
      return;
    }
    var resetting = false;
    String? error;
    final didReset = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => PopScope(
          canPop: !resetting,
          child: AlertDialog(
            scrollable: true,
            title: const Text('Apagar todos os dados?'),
            content: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Seu nome, fichas, histórico, lembretes e preferências '
                  'serão apagados do aparelho. O app voltará ao primeiro uso.',
                ),
                if (resetting) ...[
                  const SizedBox(height: 12),
                  const LinearProgressIndicator(),
                ],
                if (error != null) ...[
                  const SizedBox(height: 12),
                  Text(error!),
                ],
              ],
            ),
            actions: [
              TextButton(
                onPressed: resetting
                    ? null
                    : () => Navigator.pop(dialogContext, false),
                child: const Text('Cancelar'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Theme.of(context).colorScheme.error,
                  foregroundColor: Theme.of(context).colorScheme.onError,
                ),
                onPressed: resetting
                    ? null
                    : () async {
                        if (resetting) return;
                        setDialogState(() {
                          resetting = true;
                          error = null;
                        });
                        try {
                          if (trainingCloudBusy ||
                              widget.store.cloudApplying ||
                              widget.store.workoutActive) {
                            throw StateError(
                              'Sincronização ou treino em andamento.',
                            );
                          }
                          trainingCloudBusy = true;
                          try {
                            await trainingCloudClient.signOut();
                            await _settings.clearNativeAppData();
                            await widget.store.reset();
                            await weather?.disable();
                          } finally {
                            trainingCloudBusy = false;
                          }
                          if (dialogContext.mounted) {
                            Navigator.pop(dialogContext, true);
                          }
                        } catch (_) {
                          if (dialogContext.mounted) {
                            setDialogState(() {
                              resetting = false;
                              error =
                                  'Não foi possível apagar os dados. '
                                  'Tente novamente.';
                            });
                          }
                        }
                      },
                child: const Text('Apagar dados'),
              ),
            ],
          ),
        ),
      ),
    );
    if (mounted && didReset == true) widget.onReset();
  }

  Widget _category({
    required String title,
    required String subtitle,
    required IconData icon,
    required List<Widget> children,
    bool nested = false,
  }) => ExpansionTile(
    key: PageStorageKey<String>('settings-$title'),
    leading: MiauIcon(icon),
    title: Text(title),
    subtitle: Text(subtitle),
    trailing: const SettingsChevron.expand(),
    tilePadding: nested
        ? const EdgeInsetsDirectional.fromSTEB(14, 0, 2, 0)
        : settingsHeaderPadding,
    childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
    maintainState: true,
    children: children,
  );

  bool _appearanceBusy = false;

  bool get _showsAndroidSettings =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Widget _appearance(BuildContext context) {
    final app = context.findAncestorStateOfType<_MiauTreinoAppState>();
    if (app == null) return const SizedBox.shrink();
    final scheme = Theme.of(context).colorScheme;
    Future<void> change({
      TrainingPalette? palette,
      ThemeMode? mode,
      ExerciseIllustrationStyle? exerciseIllustrations,
    }) async {
      if (_appearanceBusy) return;
      setState(() => _appearanceBusy = true);
      try {
        await app._changeAppearance(
          palette: palette,
          mode: mode,
          exerciseIllustrations: exerciseIllustrations,
        );
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.of(this.context).showSnackBar(
            const SnackBar(
              content: Text('Não foi possível salvar a aparência.'),
            ),
          );
        }
      } finally {
        if (mounted) setState(() => _appearanceBusy = false);
      }
    }

    return _category(
      title: 'Aparência',
      subtitle: app._palette.label,
      icon: Icons.palette_outlined,
      children: [
        const Text('Paleta de cores'),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final palette in TrainingPalette.values)
              ChoiceChip(
                avatar: CircleAvatar(backgroundColor: Color(palette.seed)),
                label: Text(palette.label),
                selected: app._palette == palette,
                selectedColor: scheme.primaryContainer,
                onSelected: _appearanceBusy
                    ? null
                    : (selected) {
                        if (selected) unawaited(change(palette: palette));
                      },
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Modo de exibição'),
        Wrap(
          spacing: 8,
          children: [
            for (final (mode, label) in [
              (ThemeMode.system, 'Sistema'),
              (ThemeMode.light, 'Claro'),
              (ThemeMode.dark, 'Escuro'),
            ])
              ChoiceChip(
                label: Text(label),
                selected: app._mode == mode,
                onSelected: _appearanceBusy
                    ? null
                    : (selected) {
                        if (selected) unawaited(change(mode: mode));
                      },
              ),
          ],
        ),
        const SizedBox(height: 12),
        const Text('Ilustrações dos exercícios'),
        Wrap(
          spacing: 8,
          runSpacing: 6,
          children: [
            for (final style in ExerciseIllustrationStyle.values)
              ChoiceChip(
                label: Text(style.label),
                selected: app._exerciseIllustrations == style,
                onSelected: _appearanceBusy
                    ? null
                    : (selected) {
                        if (selected) {
                          unawaited(change(exerciseIllustrations: style));
                        }
                      },
              ),
          ],
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: widget.store,
    builder: (context, _) => ListView(
      padding: const EdgeInsets.all(12),
      children: [
        Card(
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              _category(
                title: 'Perfil',
                subtitle: widget.store.userName ?? 'Nome e linguagem',
                icon: Icons.person_rounded,
                children: [
                  _UserNameCard(store: widget.store),
                  ListTile(
                    title: const Text('Preferência de linguagem'),
                    subtitle: Text(widget.store.gender.label),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => _editGender(context, widget.store),
                  ),
                ],
              ),
              const Divider(height: 1),
              _appearance(context),
              const Divider(height: 1),
              CloudPanel(
                store: widget.store,
                onRestored: _loadSettings,
                compact: true,
              ),
              const Divider(height: 1),
              if (isAndroidPlatform || kIsWeb) ...[
                _category(
                  title: 'Backup em arquivo',
                  subtitle: 'Exportar ou importar JSON sem conta',
                  icon: Icons.folder_zip_outlined,
                  children: [
                    DataBackupCard(
                      store: widget.store,
                      onRestored: _loadSettings,
                    ),
                  ],
                ),
                const Divider(height: 1),
              ],
              if (_showsAndroidSettings) ...[
                ListTile(
                  contentPadding: settingsHeaderPadding,
                  leading: const MiauIcon(Icons.favorite_border_rounded),
                  title: const Text('Integrações fitness'),
                  subtitle: const Text('Samsung Health e Conexão Saúde'),
                  trailing: const SettingsChevron.navigate(),
                  onTap: () => Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) =>
                          FitnessScreen(history: widget.store.data.history),
                    ),
                  ),
                ),
                const Divider(height: 1),
              ],
              if (_media case final media?) ...[
                _category(
                  title: 'Minirreprodutor',
                  subtitle: 'Controles de mídia durante o treino',
                  icon: Icons.music_note_outlined,
                  children: [
                    AnimatedBuilder(
                      animation: media,
                      builder: (context, child) => Column(
                        children: [
                          SwitchListTile.adaptive(
                            contentPadding: EdgeInsets.zero,
                            title: const Text('Mostrar minirreprodutor'),
                            subtitle: const Text(
                              'Fica visível se você pausar pelo próprio minirreprodutor.',
                            ),
                            value: media.enabled,
                            onChanged: media.supported
                                ? (value) => unawaited(media.setEnabled(value))
                                : null,
                          ),
                          if (!media.hasAccess)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.help_outline),
                              title: const Text('Guia de acesso do Android'),
                              subtitle: const Text(
                                'O que fazer se aparecer “Configuração restrita”.',
                              ),
                              trailing: const Icon(Icons.chevron_right),
                              onTap: () => Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => WorkoutMediaPermissionGuide(
                                    openAppDetails: AndroidWorkoutMediaBridge
                                        .openAppDetailsSettings,
                                    openAccess: media.openAccessSettings,
                                  ),
                                ),
                              ),
                            ),
                          if (media.enabled || media.hasAccess) ...[
                            const ListTile(
                              contentPadding: EdgeInsets.zero,
                              title: Text('Acesso às notificações'),
                              subtitle: Text(
                                'Essa permissão do Android dá acesso amplo às notificações. O Miau Treino usa apenas a sessão de mídia ativa, sem ler mensagens ou guardar histórico.',
                              ),
                            ),
                            TextButton(
                              onPressed: () async {
                                final opened = await media.openAccessSettings();
                                if (!opened && context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    const SnackBar(
                                      content: Text(
                                        'Não foi possível abrir os ajustes do Android.',
                                      ),
                                    ),
                                  );
                                }
                              },
                              child: Text(
                                media.hasAccess
                                    ? 'Gerenciar ou revogar acesso'
                                    : 'Abrir acesso às notificações do Android',
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                const Divider(height: 1),
              ],
              _category(
                title: 'Treino e notificações',
                subtitle: kIsWeb
                    ? 'Horários e avisos de descanso'
                    : 'Lembretes e avisos',
                icon: Icons.notifications_rounded,
                children: [
                  if (kIsWeb) ...[
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _notificationsEnabled,
                      onChanged: _loading || _busy
                          ? null
                          : _toggleNotifications,
                      title: const Text('Som Miau no fim do descanso'),
                      subtitle: const Text(
                        'Funciona com o app visível, quando o navegador permite áudio.',
                      ),
                    ),
                    if (_notificationsEnabled)
                      ListTile(
                        title: const Text('Testar som Miau'),
                        leading: const Icon(Icons.volume_up_rounded),
                        onTap: _testWebRestSound,
                      ),
                    const ListTile(
                      title: Text('Avisos no navegador'),
                      subtitle: Text(
                        'O descanso é recalculado ao retornar. O som e o aviso podem atrasar com a tela bloqueada; alarmes exatos em segundo plano ainda não estão disponíveis.',
                      ),
                    ),
                  ],
                  if (!kIsWeb) ...[
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _notificationsEnabled,
                      onChanged: _loading || _busy
                          ? null
                          : _toggleNotifications,
                      title: const Text('Ativar notificações'),
                      subtitle: const Text(
                        'Para avisos do treino e do fim do descanso.',
                      ),
                      activeTrackColor: Theme.of(context).colorScheme.primary,
                    ),
                    if (isAndroidPlatform && !_notificationsEnabled)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Abrir notificações no Android'),
                        subtitle: const Text(
                          'Se você negou a permissão, pode ativá-la por aqui.',
                        ),
                        trailing: const Icon(Icons.open_in_new),
                        onTap: _loading || _busy
                            ? null
                            : _openAndroidNotificationSettings,
                      ),
                    if (isAndroidPlatform && _notificationsEnabled)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Canal Treino em andamento'),
                        subtitle: const Text(
                          'Confira se o Android permite mostrar o treino na gaveta.',
                        ),
                        trailing: const Icon(Icons.open_in_new),
                        onTap: _loading || _busy
                            ? null
                            : () => _openAndroidNotificationSettings(
                                workoutChannel: true,
                              ),
                      ),
                    if ((_notificationsEnabled || _reminderTime != null) &&
                        _needsRestAlarmPermission)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Permitir alarmes exatos'),
                        subtitle: const Text(
                          'Sem essa permissão, os avisos programados podem atrasar.',
                        ),
                        trailing: const Icon(Icons.open_in_new),
                        onTap: _openRestAlarmSettings,
                      ),
                  ],
                  if (isAndroidPlatform || kIsWeb) ...[
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _reminderTime != null,
                      onChanged: _loading || _reminderBusy
                          ? null
                          : _changeReminder,
                      title: const Text(
                        kIsWeb
                            ? 'Horário habitual de treino'
                            : 'Lembrete de treino',
                      ),
                      subtitle: const Text(
                        kIsWeb
                            ? 'Planeje seus dias de treino. Os lembretes web são opcionais.'
                            : 'Receba um aviso 1 hora antes do horário habitual.',
                      ),
                      activeTrackColor: Theme.of(context).colorScheme.primary,
                    ),
                    if (_reminderTime case final minute?)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        leading: const Icon(Icons.schedule_rounded),
                        title: const Text('Horário habitual'),
                        subtitle: Text(_asTime(minute).format(context)),
                        onTap: _reminderBusy
                            ? null
                            : () => _changeReminder(true),
                      ),
                    if (_reminderTime != null) ...[
                      const Text('Dias de treino'),
                      Wrap(
                        spacing: 6,
                        children: [
                          for (final (day, label) in [
                            (1, 'Seg'),
                            (2, 'Ter'),
                            (3, 'Qua'),
                            (4, 'Qui'),
                            (5, 'Sex'),
                            (6, 'Sáb'),
                            (7, 'Dom'),
                          ])
                            FilterChip(
                              label: Text(label),
                              selected: _reminderDays.contains(day),
                              onSelected: _reminderBusy
                                  ? null
                                  : (selected) =>
                                        _changeReminderDays(day, selected),
                            ),
                        ],
                      ),
                    ],
                  ],

                  if (kIsWeb)
                    WebPushSettings(minute: _reminderTime, days: _reminderDays),
                  if (_updateMessage != null && !_busy) Text(_updateMessage!),
                ],
              ),
              const Divider(height: 1),
              _category(
                title: 'Mensalidade',
                subtitle: widget.store.data.paymentDue == null
                    ? 'Configurar vencimento'
                    : '${DateFormat('dd/MM/yyyy').format(widget.store.data.paymentDue!)} · ${NumberFormat.simpleCurrency(locale: 'pt_BR').format(widget.store.data.monthlyAmount)}',
                icon: Icons.calendar_month_rounded,
                children: [
                  _PaymentCard(
                    data: widget.store.data,
                    onEdit: () => _showPaymentEditor(context, widget.store),
                    onPaid: () => _confirmPayment(context, widget.store),
                  ),
                ],
              ),
              const Divider(height: 1),
              _category(
                title: 'Dados e privacidade',
                subtitle: 'Armazenamento e exclusão local',
                icon: Icons.shield_outlined,
                children: [
                  const ListTile(
                    title: Text('Seus dados ficam no aparelho'),
                    subtitle: Text(
                      'A Conta Miau é opcional. Excluir a conta ou o backup na nuvem é uma ação diferente de apagar os dados locais.',
                    ),
                  ),
                  if (kIsWeb)
                    const ListTile(
                      subtitle: Text(
                        'Limpar os dados do site pode apagar o histórico local. Exporte um backup ou sincronize com a Conta Miau.',
                      ),
                    ),
                  ListTile(
                    leading: Icon(
                      Icons.delete_forever_rounded,
                      color: Theme.of(context).colorScheme.error,
                    ),
                    title: const Text('Apagar todos os dados'),
                    subtitle: const Text('Voltar ao primeiro uso do app'),
                    enabled: !_loading && !_busy,
                    onTap: _confirmReset,
                  ),
                ],
              ),
              const Divider(height: 1),
              _category(
                title: 'Sobre o Miau Treino',
                subtitle: 'Versão, novidades e atualizações',
                icon: Icons.info_outline_rounded,
                children: [
                  ListTile(
                    leading: const MiauIcon(Icons.new_releases_rounded),
                    title: const Text('Novidades'),
                    trailing: const Icon(Icons.chevron_right_rounded),
                    onTap: () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const WhatsNewScreen(),
                      ),
                    ),
                  ),
                  if (kIsWeb) ...[
                    const PwaInstallNotice(inSettings: true),
                    PwaUpdateNotice(store: widget.store, inSettings: true),
                  ] else ...[
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      value: _automaticUpdatesEnabled,
                      onChanged: _loading || _busy
                          ? null
                          : _toggleAutomaticUpdates,
                      title: const Text('Avisar sobre novas versões'),
                      subtitle: const Text(
                        'Verifica ao abrir o app e mostra as novidades quando há uma atualização.',
                      ),
                      activeTrackColor: Theme.of(context).colorScheme.primary,
                    ),
                    if (_loading || _busy) ...[
                      const SizedBox(height: 8),
                      const LinearProgressIndicator(),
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
                          color: context.workoutInk.withValues(alpha: 0.72),
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _loading || _busy ? null : _checkForUpdate,
                        icon: const Icon(Icons.system_update_alt_rounded),
                        label: const Text('Verificar atualização'),
                      ),
                    ),
                    Align(
                      alignment: Alignment.centerLeft,
                      child: TextButton.icon(
                        onPressed: _busy
                            ? null
                            : () => openOfficialReleasePage(context, _settings),
                        icon: const Icon(Icons.open_in_new_rounded),
                        label: const Text('Abrir releases no navegador'),
                      ),
                    ),
                  ],
                  const _AppAboutCard(),
                ],
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class _UserNameCard extends StatelessWidget {
  const _UserNameCard({required this.store});
  final TrainingStore store;

  @override
  Widget build(BuildContext context) => Material(
    color: context.workoutCard,
    borderRadius: BorderRadius.circular(20),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      leading: CircleAvatar(
        backgroundColor: context.workoutTint,
        child: Icon(Icons.person_rounded, color: context.workoutPrimary),
      ),
      title: const Text('Seu nome'),
      subtitle: Text(store.userName ?? 'Toque para adicionar'),
      trailing: Icon(Icons.edit_rounded, color: context.workoutPrimary),
      onTap: () => _showUserNameEditor(context, store),
    ),
  );
}

Future<void> _showUserNameEditor(
  BuildContext context,
  TrainingStore store,
) async {
  var editedName = store.userName ?? '';
  final name = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      scrollable: true,
      icon: const MiauIcon(Icons.person_rounded, size: 48),
      title: const Text('Seu nome', textAlign: TextAlign.center),
      content: TextFormField(
        initialValue: editedName,
        onChanged: (value) => editedName = value,
        textInputAction: TextInputAction.done,
        textCapitalization: TextCapitalization.words,
        onFieldSubmitted: (value) => Navigator.pop(dialogContext, value),
        decoration: const InputDecoration(
          labelText: 'Nome',
          floatingLabelBehavior: FloatingLabelBehavior.never,
          prefixIcon: Icon(Icons.person_rounded),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, editedName),
          child: const Text('Salvar'),
        ),
      ],
    ),
  );
  if (name != null) await store.saveUserName(name);
}

Future<void> _showWorkoutSheet(
  BuildContext context,
  TrainingStore store,
  Workout workout,
) async {
  final start = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    builder: (sheetContext) => ListenableBuilder(
      listenable: store,
      builder: (_, _) {
        final current = store.data.workouts
            .where((item) => item.id == workout.id)
            .firstOrNull;
        if (current == null) return const SizedBox.shrink();
        return SafeArea(
          child: FractionallySizedBox(
            heightFactor: .75,
            child: Column(
              children: [
                ListTile(title: Text(current.name)),
                Expanded(
                  child: ListView(
                    children: [
                      for (final exercise in current.exercises)
                        ListTile(
                          title: Text(exercise.name),
                          subtitle: Text(
                            exercise.isTimed
                                ? exercise.timedSummary
                                : '${exercise.sets} × ${exercise.reps} · ${_weightText(exercise.weight)} kg',
                          ),
                        ),
                    ],
                  ),
                ),
                OutlinedButton.icon(
                  onPressed: () =>
                      _showWorkoutEditor(sheetContext, store, current),
                  icon: const Icon(Icons.tune_rounded),
                  label: const Text('Ajustar treino'),
                ),
                FilledButton(
                  onPressed: current.exercises.isEmpty
                      ? null
                      : () => Navigator.pop(sheetContext, true),
                  child: const Text('Iniciar treino'),
                ),
                const SizedBox(height: 12),
              ],
            ),
          ),
        );
      },
    ),
  );
  if (start == true && context.mounted) {
    final current = store.data.workouts
        .where((item) => item.id == workout.id)
        .firstOrNull;
    if (current != null && current.exercises.isNotEmpty) {
      unawaited(_startWorkout(context, store, current, openExercise: true));
    }
  }
}

Future<void> _startWorkout(
  BuildContext context,
  TrainingStore store,
  Workout workout, {
  ActiveSession? resume,
  bool openExercise = false,
  _HomeShellState? home,
  bool initialVisible = true,
}) async {
  final shell = home ?? context.findAncestorStateOfType<_HomeShellState>();
  if (shell == null || store.cloudApplying) return;
  if (store.workoutRouteActive ||
      (store.activeSession != null && resume == null)) {
    if (shell._session != null &&
        store.activeSession?.workout.id == workout.id) {
      shell._showSession();
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Já existe um treino em andamento.')),
      );
    }
    return;
  }
  store.workoutRouteActive = true;
  try {
    WeeklyPlanSnapshot? plan = resume?.weeklyPlan;
    if (resume == null) {
      TrainingReminder? reminder;
      try {
        reminder = await AppSettings().backupReminder();
      } catch (_) {
        // Training remains available when the native schedule is unavailable.
      }
      final groups = {
        for (final item in store.data.workouts)
          for (final exercise in item.exercises)
            ...muscleGroupsFromFocus(exercise.focus),
      }.toList()..sort();
      final currentDay = clock.now().toLocal();
      final monday = DateTime.utc(
        currentDay.year,
        currentDay.month,
        currentDay.day,
      ).subtract(Duration(days: currentDay.weekday - 1));
      final prior = store.data.history.where((record) {
        final day = record.date.toLocal();
        final calendar = DateTime.utc(day.year, day.month, day.day);
        return record.weeklyPlan != null &&
            !calendar.isBefore(monday) &&
            calendar.isBefore(monday.add(const Duration(days: 7)));
      }).toList()..sort((a, b) => a.date.compareTo(b.date));
      plan =
          prior.firstOrNull?.weeklyPlan ??
          WeeklyPlanSnapshot(
            days: reminder?.minute == null ? [] : reminder!.days,
            groups: groups,
          );
    }
    if (!shell.mounted) return;
    shell._attachSession(
      workout: workout,
      resume: resume,
      plan: plan,
      openExercise: openExercise,
      initialVisible: initialVisible,
    );
  } finally {
    if (shell._session == null) store.workoutRouteActive = false;
  }
}

Future<void> _showWorkoutEditor(
  BuildContext context,
  TrainingStore store,
  Workout workout,
) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: context.workoutPaper,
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

  Future<void> _moveExercise(int from, int to) async {
    if (from == to) return;
    final exercises = [...workout.exercises];
    exercises.insert(to, exercises.removeAt(from));
    await store.saveWorkout(workout.copyWith(exercises: exercises));
  }

  Future<void> _removeExercise(BuildContext context, Exercise exercise) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir exercício?'),
        content: Text('Remover “${exercise.name}” da ficha?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    final current = store.data.workouts
        .where((item) => item.id == workout.id)
        .firstOrNull;
    if (current == null) return;
    await store.saveWorkout(
      current.copyWith(
        exercises: current.exercises
            .where((item) => item.id != exercise.id)
            .toList(),
      ),
    );
  }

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
                color: context.workoutInk.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(4),
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(workout.name, style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 4),
          Text(
            'Toque para editar, arraste para reordenar ou use o menu para excluir.',
            style: TextStyle(
              fontSize: 13,
              color: context.workoutInk.withValues(alpha: 0.65),
            ),
          ),
          const SizedBox(height: 12),
          Flexible(
            child: ReorderableListView(
              key: const ValueKey('workout-editor-list'),
              shrinkWrap: true,
              buildDefaultDragHandles: false,
              onReorderItem: _moveExercise,
              footer: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  alignment: AlignmentDirectional.centerStart,
                  minimumSize: const Size(0, 48),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                ),
                onPressed: () async {
                  final choice = await pickExerciseName(context);
                  if (choice == null || !context.mounted) return;
                  final newExercise = await _editExercise(
                    context,
                    Exercise(
                      id: DateTime.now().microsecondsSinceEpoch.toString(),
                      name: choice.name,
                      focus: choice.focus,
                      durationSeconds: choice.durationSeconds,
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
              children: [
                for (final (index, exercise) in workout.exercises.indexed)
                  Padding(
                    key: ValueKey(exercise.id),
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Material(
                      color: context.workoutCard,
                      borderRadius: BorderRadius.circular(14),
                      clipBehavior: Clip.antiAlias,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 14,
                          vertical: 4,
                        ),
                        leading: ReorderableDragStartListener(
                          index: index,
                          child: Tooltip(
                            message: 'Arrastar ${exercise.name}',
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 10,
                                horizontal: 4,
                              ),
                              child: Icon(
                                Icons.drag_handle_rounded,
                                color: context.workoutPrimary,
                              ),
                            ),
                          ),
                        ),
                        title: Text(
                          exercise.name,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        subtitle: Text(
                          exercise.isTimed
                              ? exercise.timedSummary
                              : '${exercise.sets} séries · ${exercise.reps} rep · ${_weightText(exercise.weight)} · ${exercise.restSeconds}s descanso',
                        ),
                        trailing: PopupMenuButton<_ExerciseAction>(
                          tooltip: 'Opções de ${exercise.name}',
                          onSelected: (action) async {
                            switch (action) {
                              case _ExerciseAction.up:
                                await _moveExercise(index, index - 1);
                              case _ExerciseAction.down:
                                await _moveExercise(index, index + 1);
                              case _ExerciseAction.delete:
                                await _removeExercise(context, exercise);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: _ExerciseAction.up,
                              enabled: index > 0,
                              child: const Text('Mover para cima'),
                            ),
                            PopupMenuItem(
                              value: _ExerciseAction.down,
                              enabled: index + 1 < workout.exercises.length,
                              child: const Text('Mover para baixo'),
                            ),
                            const PopupMenuItem(
                              value: _ExerciseAction.delete,
                              child: Text('Excluir exercício'),
                            ),
                          ],
                        ),
                        onTap: () async {
                          final changed = await _editExercise(
                            context,
                            exercise,
                          );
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
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

enum _ExerciseAction { up, down, delete }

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
  late final timedSets = TextEditingController(
    text: '${widget.exercise.timedSets}',
  );
  late var _isTimed = widget.exercise.isTimed;
  late final duration = TextEditingController(
    text: '${widget.exercise.isTimed ? widget.exercise.durationSeconds : 600}',
  );
  late final speed = TextEditingController(
    text: widget.exercise.speedKmh > 0
        ? widget.exercise.speedKmh.toString().replaceAll('.', ',')
        : '',
  );
  String? _timeError;
  String? _weightError;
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
    duration.dispose();
    timedSets.dispose();
    speed.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
    titlePadding: const EdgeInsets.fromLTRB(20, 22, 20, 12),
    contentPadding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
    title: const Text('Ajustar exercício'),
    content: SizedBox(
      width: 480,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _exerciseField(name, 'Nome do exercício'),
            _exerciseField(focus, 'Grupo muscular'),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Por tempo ou velocidade'),
              value: _isTimed,
              onChanged: (value) => setState(() {
                _isTimed = value;
                _timeError = null;
              }),
            ),
            if (_isTimed) ...[
              _exerciseField(duration, 'Duração (segundos)', numeric: true),
              _exerciseField(timedSets, 'Séries por tempo', numeric: true),
              _exerciseField(
                rest,
                'Descanso entre séries (segundos)',
                numeric: true,
              ),
              _exerciseField(
                speed,
                'Velocidade opcional (km/h)',
                numeric: true,
                decimal: true,
              ),
              if (_timeError case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
            ] else ...[
              _exerciseField(sets, 'Séries', numeric: true),
              _exerciseField(reps, 'Repetições', numeric: true),
              _exerciseField(
                weight,
                'Carga (kg)',
                numeric: true,
                decimal: true,
              ),
              if (_weightError case final error?)
                Text(
                  error,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              _exerciseField(rest, 'Descanso (segundos)', numeric: true),
            ],
          ],
        ),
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
          final nextTimedSets = int.tryParse(timedSets.text.trim());
          final nextReps = int.tryParse(reps.text) ?? 12;
          final nextRest = int.tryParse(rest.text) ?? 60;
          final seconds = _isTimed ? int.tryParse(duration.text.trim()) : 0;
          final speedText = speed.text.trim().replaceAll(',', '.');
          final kmh = _isTimed && speedText.isNotEmpty
              ? double.tryParse(speedText)
              : 0.0;
          if (_isTimed &&
              (seconds == null ||
                  seconds < 1 ||
                  seconds > 86400 ||
                  kmh == null ||
                  !kmh.isFinite ||
                  kmh < 0)) {
            setState(
              () => _timeError =
                  'Informe uma duração de até 24 h em segundos e uma velocidade válida, se desejar.',
            );
            return;
          }
          if (_isTimed &&
              (nextTimedSets == null ||
                  nextTimedSets < 1 ||
                  nextTimedSets > 20 ||
                  nextRest < 0)) {
            setState(
              () => _timeError =
                  'Informe entre 1 e 20 séries e um descanso válido.',
            );
            return;
          }
          if (name.text.trim().isEmpty ||
              (!_isTimed && (nextSets < 1 || nextReps < 1 || nextRest < 0))) {
            return;
          }
          final nextWeight = _isTimed
              ? widget.exercise.weight
              : _parseExerciseWeight(weight.text);
          if (nextWeight == null) {
            setState(() => _weightError = 'Informe uma carga válida.');
            return;
          }
          Navigator.pop(
            context,
            widget.exercise.copyWith(
              name: name.text.trim(),
              focus: focus.text.trim().isEmpty ? 'Geral' : focus.text.trim(),
              sets: nextSets.clamp(1, 20).toInt(),
              reps: nextReps.clamp(1, 100).toInt(),
              weight: nextWeight,
              restSeconds: nextRest.clamp(0, 600).toInt(),
              durationSeconds: seconds,
              timedSets: nextTimedSets ?? 1,
              speedKmh: kmh,
            ),
          );
        },
        child: const Text('Salvar'),
      ),
    ],
  );
}

Widget _exerciseField(
  TextEditingController controller,
  String label, {
  bool numeric = false,
  bool decimal = false,
}) => Padding(
  padding: const EdgeInsets.only(bottom: 12),
  child: Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ExcludeSemantics(child: Text(label)),
      const SizedBox(height: 4),
      Semantics(
        label: label,
        child: TextField(
          controller: controller,
          keyboardType: numeric
              ? TextInputType.numberWithOptions(decimal: decimal)
              : TextInputType.text,
        ),
      ),
    ],
  ),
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

Future<void> _confirmPayment(BuildContext context, TrainingStore store) async {
  final due = store.data.paymentDue;
  final next = store.data.nextPaymentDue;
  if (due == null || next == null) return;
  final formatted = DateFormat('dd/MM/yyyy').format(next);
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Mensalidade paga?'),
      content: Text('O próximo vencimento será em $formatted.'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(dialogContext, true),
          child: const Text('Confirmar pagamento'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) return;
  try {
    await store.markPaymentPaid(due);
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('Mensalidade paga! Próximo vencimento: $formatted.'),
      ),
    );
  } catch (_) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Não foi possível registrar o pagamento. Confira o vencimento e tente novamente.',
        ),
      ),
    );
  }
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
  const _SessionScreen({
    super.key,
    required this.store,
    required this.workout,
    this.resume,
    this.weeklyPlan,
    this.openExercise = false,
    required this.visible,
    required this.onMinimize,
    required this.onClose,
    required this.onReveal,
    required this.clockUpdates,
  });
  final bool visible;
  final VoidCallback onMinimize;
  final VoidCallback onClose;
  final VoidCallback onReveal;
  final ValueNotifier<DateTime?> clockUpdates;
  final TrainingStore store;
  final Workout workout;
  final WeeklyPlanSnapshot? weeklyPlan;
  final bool openExercise;

  /// A saved session to continue (after the app was closed mid-workout).
  final ActiveSession? resume;

  @override
  State<_SessionScreen> createState() => _SessionScreenState();
}

class _SessionScreenState extends State<_SessionScreen>
    with WidgetsBindingObserver {
  late final WorkoutMediaController? _media;
  bool _mediaRouteActive = false;
  bool _showDetails = false;
  String? _expandedExerciseId;
  bool _showList = true;
  late Workout _workout;
  late List<int> _completed;
  final _performedSets = <PerformedSet>[];
  final _setDrafts = <String, PerformedSet>{};
  final _timedDeadlines = <String, DateTime>{};
  final _startedExerciseIds = <String>{};
  late final String _notificationRunId;
  int _actionRevision = 0;
  final _beforeCheck = <String, int>{};
  Set<String> get _trainedMuscleGroups => {
    for (final set in _performedSets) ...muscleGroupsFromFocus(set.focus),
    for (var i = 0; i < _completed.length; i++)
      if (_completed[i] > 0)
        ...muscleGroupsFromFocus(_workout.exercises[i].focus),
  };
  final _now = clock.now;
  late final DateTime _started;
  late final ValueNotifier<int> _elapsedSeconds;
  late final String _sessionId;
  Timer? _clock;
  static int _nextRestId = 0;
  DateTime? _restEndsAt;
  String? _restExerciseId;
  String? _restNotificationId;
  bool _restNotificationScheduled = false;
  Future<void>? _restExtension;
  int _restRemaining = 0;
  DateTime? _blockSetUntil;
  int _exerciseIndex = 0;
  bool _finished = false;
  bool _finishing = false;
  Future<void>? _sessionOverlay;

  bool get _supportsWorkoutNotification =>
      workoutNotificationSupportOverride ?? isAndroidPlatform;

  Object? _workoutNoticeState;
  bool _workoutNoticeHelpShown = false;
  bool _waitForWorkoutFinish = false;
  DateTime? _lastActivity;
  bool _saveWarningShown = false;
  bool _minimizing = false;
  WebRestLifecycle? _webRestLifecycle;

  void _sessionSaveWarning(Object error) {
    if (!mounted || _saveWarningShown) return;
    _saveWarningShown = true;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'Não foi possível salvar o progresso no aparelho. Evite fechar o app e tente novamente.',
        ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _media = _newWorkoutMediaController();
    if (_media case final media?) unawaited(media.initialize());
    WidgetsBinding.instance.addObserver(this);
    final resume = widget.resume;
    final random = math.Random.secure();
    _notificationRunId = List.generate(
      8,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    _sessionId =
        resume?.id ??
        List.generate(
          16,
          (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
        ).join();
    if (resume == null) {
      _started = _now();
      _workout = widget.workout;
      _completed = _workout.exercises.map((_) => 0).toList();
      if (widget.openExercise) _showList = false;
    } else {
      _started = resume.started;
      _workout = resume.workout;
      _completed = [...resume.completed];
      _performedSets.addAll(resume.performedSets ?? const []);
      _setDrafts.addAll(resume.setDrafts);
      _timedDeadlines.addAll(resume.timedDeadlines);
      _startedExerciseIds.addAll(resume.startedExerciseIds);
      _startedExerciseIds.addAll(resume.timedDeadlines.keys);
      _beforeCheck.addAll(resume.beforeCheck);
      _exerciseIndex = resume.exerciseIndex;
      if (widget.openExercise) _showList = _allExercisesDone;
      _lastActivity = resume.lastActivity;
      _restNotificationId = resume.restNotificationId;
      _restNotificationScheduled = resume.restNotificationId != null;
      if (resume.restEndsAt case final restEndsAt?) {
        // The first clock tick either resumes the countdown or, if the rest
        // already ended while the app was closed, moves on.
        _restEndsAt = restEndsAt;
        _restExerciseId = resume.restExerciseId ?? _exercise.id;
        _restRemaining = 1;
        _showList = false;
      }
      _showList = resume.showList ?? _showList;
      _showDetails = resume.showDetails;
      if (resume.exerciseExpanded && !_showList) {
        _expandedExerciseId = _exercise.id;
      }
    }
    _elapsedSeconds = ValueNotifier(_elapsedAt(_now()));
    if (_supportsWorkoutNotification) {
      _restNotificationChannel.setMethodCallHandler(_handleWorkoutNotice);
    }
    _persist();
    _startClock();
    if (_restEndsAt != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshClock();
      });
    }
    if (kIsWeb) {
      _webRestLifecycle = WebRestLifecycle(() {
        if (!mounted) return;
        if (!webRestVisible) {
          _clock?.cancel();
          _clock = null;
          return;
        }
        _refreshClock();
        _startClock();
      });
    }
  }

  /// Saves the session after every change so it survives the app being
  /// closed by the system in the background.
  ActiveSession _sessionSnapshot({
    DateTime? restOverride,
    bool? alarmOverride,
  }) => ActiveSession(
    workout: _workout,
    started: _started,
    id: _sessionId,
    completed: [..._completed],
    performedSets: [..._performedSets],
    setDrafts: Map.of(_setDrafts),
    weeklyPlan: widget.weeklyPlan,
    exerciseIndex: _exerciseIndex,
    showList: _showList,
    showDetails: _showDetails,
    exerciseExpanded: _expandedExerciseId == _exercise.id,
    lastActivity: _lastActivity,
    restEndsAt: restOverride ?? _restEndsAt,
    restExerciseId: _restExerciseId,
    restNotificationId: (alarmOverride ?? _restNotificationScheduled)
        ? _restNotificationId
        : null,
    timedDeadlines: Map.of(_timedDeadlines),
    startedExerciseIds: Set.of(_startedExerciseIds),
    beforeCheck: Map.of(_beforeCheck),
  );

  void _persist() {
    if (_finishing || _finished || _restExtension != null) {
      return;
    }
    _publishWorkoutStatus();
    unawaited(
      widget.store
          .saveActiveSession(_sessionSnapshot())
          .catchError(_sessionSaveWarning),
    );
  }

  String get _notificationSetKey {
    if (_finished ||
        _finishing ||
        _allExercisesDone ||
        _restRemaining > 0 ||
        !_exercise.showsSets ||
        _waitingToStart ||
        _done >= _exercise.completionCount ||
        _lastSetOfWorkout) {
      return '';
    }
    return '$_sessionId:$_notificationRunId:$_actionRevision';
  }

  void _publishWorkoutStatus() {
    if (!_supportsWorkoutNotification || _finishing || _finished) return;
    final rest = _restEndsAt?.millisecondsSinceEpoch ?? 0;
    final setKey = _notificationSetKey;
    final workoutName = _workout.name;
    final exerciseName = _restOrigin?.name ?? _exercise.name;
    final canSkipRest = !_allExercisesDone;
    final state = (rest, setKey, workoutName, exerciseName, canSkipRest);
    if (_workoutNoticeState == state) return;
    _workoutNoticeState = state;
    unawaited(() async {
      try {
        final preferences = await SharedPreferences.getInstance();
        if (!mounted ||
            _finishing ||
            _finished ||
            _workoutNoticeState != state) {
          return;
        }
        // A saved opt-out stays off. Without a saved choice, Android's own
        // notification permission is the source of truth.
        if (preferences.getBool(AppSettings.notificationsKey) == false) {
          _workoutNoticeState = null;
          await _sendRestCommand('cancelWorkoutStatus', {});
          return;
        }
        final posted = await _restNotificationChannel
            .invokeMethod<bool>('showWorkoutStatus', {
              'started': _started.millisecondsSinceEpoch,
              'rest': rest,
              'setKey': setKey,
              'workoutName': workoutName,
              'exerciseName': exerciseName,
              'canSkipRest': canSkipRest,
            });
        if (!mounted || _workoutNoticeState != state) return;
        if (posted == false) {
          _workoutNoticeState = null;
          _showWorkoutNoticeHelp();
        }
      } catch (_) {
        // The workout continues if the optional notification is unavailable.
      }
    }());
  }

  void _showWorkoutNoticeHelp() {
    if (_workoutNoticeHelpShown ||
        _finished ||
        _finishing ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed) {
      return;
    }
    _workoutNoticeHelpShown = true;
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      SnackBar(
        content: const Text(
          'O Android não mostrou o treino na gaveta de notificações.',
        ),
        action: SnackBarAction(
          label: 'Ajustes',
          onPressed: () async {
            try {
              await AppSettings().openWorkoutNotificationSettings();
            } catch (_) {
              // The workout remains available even without system settings.
            }
          },
        ),
      ),
    );
  }

  String? get _notificationRestKey {
    final deadline = _restEndsAt;
    if (deadline == null || _restRemaining <= 0 || !deadline.isAfter(_now())) {
      return null;
    }
    return 'rest:${deadline.millisecondsSinceEpoch}';
  }

  Future<void> _handleWorkoutNotice(MethodCall call) async {
    if (call.method != 'workoutAction' ||
        !mounted ||
        _finishing ||
        _finished ||
        _minimizing ||
        _sessionOverlay != null ||
        _restExtension != null) {
      return;
    }
    final action = call.arguments;
    if (action == 'open') {
      if (ModalRoute.of(context)?.isCurrent == true) widget.onReveal();
    } else if (action == 'elapsed:${_restEndsAt?.millisecondsSinceEpoch}' &&
        _restEndsAt != null) {
      _refreshClock();
    } else if (action == 'finish') {
      if (ModalRoute.of(context)?.isCurrent != true) return;
      widget.onReveal();
      await _confirmFinish(context, alwaysAsk: true);
      if (mounted && !_finishing && !_finished) {
        _workoutNoticeState = null;
        _publishWorkoutStatus();
      }
    } else if (action is String && action == _notificationRestKey) {
      if (!_allExercisesDone) _skipRest();
    } else if (action is String &&
        action.isNotEmpty &&
        action == _notificationSetKey) {
      if (_setTransitionBlocked) {
        // The native action consumes its key. Issue a fresh key without
        // completing a set during the same transition guard as the screen.
        setState(() => _actionRevision++);
        _persist();
        return;
      }
      _markSet();
    }
  }

  Future<void> _minimizeWorkout() async {
    if (_finishing ||
        _finished ||
        _sessionOverlay != null ||
        _minimizing ||
        _restExtension != null) {
      return;
    }
    setState(() => _minimizing = true);
    try {
      await widget.store.saveActiveSession(_sessionSnapshot());
      if (!mounted) return;
      // Keep the transition guard until the hidden widget is mounted.
      widget.clockUpdates.value = _now();
      widget.onMinimize();
    } catch (error) {
      if (!mounted) return;
      setState(() => _minimizing = false);
      _sessionSaveWarning(error);
      _refreshClock();
    }
  }

  void _startClock() {
    if (_clock != null ||
        _finishing ||
        _finished ||
        (kIsWeb && !webRestVisible)) {
      return;
    }
    switch (WidgetsBinding.instance.lifecycleState) {
      case AppLifecycleState.paused ||
          AppLifecycleState.hidden ||
          AppLifecycleState.detached:
        return;
      default:
        _clock = Timer.periodic(
          const Duration(seconds: 1),
          (_) => _refreshClock(),
        );
    }
  }

  void _refreshClock() {
    if (!mounted ||
        _finishing ||
        _finished ||
        _minimizing ||
        _restExtension != null ||
        (kIsWeb && !webRestVisible)) {
      return;
    }
    final restEndsAt = _restEndsAt;
    final now = _now();
    if (restEndsAt != null && restEndsAt.isAfter(now)) {
      _restRemaining =
          (restEndsAt.difference(now).inMicroseconds /
                  Duration.microsecondsPerSecond)
              .ceil();
    }
    if (widget.visible) {
      _elapsedSeconds.value = _elapsedAt(now);
    } else {
      widget.clockUpdates.value = now;
    }
    if (restEndsAt != null && !restEndsAt.isAfter(now)) {
      void finishRest() {
        if (_restingOnCurrent) {
          // Avoid a tap meant for Skip turning into Complete at expiry.
          _blockSetUntil = now.add(const Duration(milliseconds: 650));
        }
        _completeRestProgress();
      }

      if (widget.visible) {
        setState(finishRest);
      } else {
        finishRest();
      }
      _endRestNotification('deliverRestFinished');
      if (kIsWeb) {
        _announceWebRestFinished(restEndsAt, now);
      } else if (isAndroidPlatform &&
          !_finished &&
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
          now.difference(restEndsAt) <= const Duration(seconds: 30)) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          const SnackBar(content: Text('Miau! Descanso concluído.')),
        );
      }
      if (_finished) {
        unawaited(_finish(endedAt: restEndsAt));
      } else {
        _persist();
      }
    }
  }

  void _announceWebRestFinished(DateTime deadline, DateTime now) {
    if (!_finished) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        const SnackBar(content: Text('Miau! Descanso concluído.')),
      );
    }
    // Don't replay old sounds when reopening an hours-old session.
    if (now.difference(deadline) <= const Duration(seconds: 30)) {
      unawaited(_playRestIfEnabled());
    }
  }

  Future<void> _playRestIfEnabled() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (mounted && (prefs.getBool(AppSettings.notificationsKey) ?? false)) {
        await playWebRestSound();
      }
    } catch (_) {
      // The browser may block audio; the workout continues normally.
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed) {
      _clock?.cancel();
      _clock = null;
      // Persist the in-app session without yielding it to a native owner.
      if (isAndroidPlatform &&
          state == AppLifecycleState.paused &&
          _sessionOverlay == null &&
          !_minimizing) {
        _persist();
      }
      return;
    }
    _refreshClock();
    _startClock();
    _workoutNoticeState = null;
    _publishWorkoutStatus();
  }

  @override
  void didUpdateWidget(covariant _SessionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.visible != oldWidget.visible) {
      if (widget.visible) {
        _elapsedSeconds.value = _elapsedAt(_now());
      } else {
        _minimizing = false;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _refreshClock();
      });
    }
  }

  @override
  void dispose() {
    if (_supportsWorkoutNotification) {
      _restNotificationChannel.setMethodCallHandler(null);
      unawaited(_sendRestCommand('cancelWorkoutStatus', {}));
    }
    _media?.dispose();
    WidgetsBinding.instance.removeObserver(this);
    _clock?.cancel();
    _elapsedSeconds.dispose();
    _webRestLifecycle?.dispose();
    _endRestNotification('cancelRestFinished');
    super.dispose();
  }

  bool get _allExercisesDone => _workout.exercises.indexed.every(
    (entry) => _completed[entry.$1] >= entry.$2.completionCount,
  );

  Exercise get _exercise => _workout.exercises[_exerciseIndex];
  int get _done => _completed[_exerciseIndex];
  bool get _waitingToStart =>
      _done == 0 && !_startedExerciseIds.contains(_exercise.id);
  bool get _lastSetOfWorkout =>
      _done + 1 == _exercise.completionCount && _nextPending == null;
  bool get _sessionActionBlocked =>
      _finished ||
      _finishing ||
      _minimizing ||
      _restExtension != null ||
      _sessionOverlay != null;
  bool get _setTransitionBlocked => _blockSetUntil?.isAfter(_now()) == true;

  void _startTimedSet(Exercise exercise) {
    _timedDeadlines[exercise.id] = _now().add(
      Duration(seconds: exercise.durationSeconds),
    );
  }

  void _startExercise() {
    if (_sessionActionBlocked ||
        _setTransitionBlocked ||
        !_waitingToStart ||
        _restingOnCurrent) {
      return;
    }
    setState(() {
      _startedExerciseIds.add(_exercise.id);
      _actionRevision++;
      _blockSetUntil = _now().add(const Duration(milliseconds: 300));
      if (_exercise.isTimed) _startTimedSet(_exercise);
    });
    _persist();
  }

  bool get _restingOnCurrent =>
      _restRemaining > 0 && _restExerciseId == _exercise.id;
  Exercise? get _restOrigin => _restRemaining > 0
      ? _workout.exercises
            .where((exercise) => exercise.id == _restExerciseId)
            .firstOrNull
      : null;
  int get _currentSetIndex => (_restingOnCurrent ? _done - 1 : _done)
      .clamp(0, _exercise.completionCount - 1)
      .toInt();

  String get _restMessage {
    if (_done < _exercise.completionCount) return 'Próxima: série ${_done + 1}';
    final next = _nextPending;
    if (next != null) {
      return 'Próximo exercício: ${_workout.exercises[next].name}';
    }
    return 'Fim do treino';
  }

  int _durationMinutes(DateTime endedAt) {
    final elapsed = endedAt.difference(_started);
    if (elapsed <= Duration.zero) return 1;
    return (elapsed.inMicroseconds / Duration.microsecondsPerMinute).ceil();
  }

  String get _primaryActionLabel {
    if (_restingOnCurrent) return 'Pular descanso';
    if (_waitingToStart) return 'Iniciar exercício';
    if (_done >= _exercise.completionCount) return 'Exercício concluído';
    if (_lastSetOfWorkout) {
      return 'Concluir treino';
    }
    return _exercise.showsSets ? 'Concluir série' : 'Concluir exercício';
  }

  // A tap on the visible strength values edits the next set only. No
  // measurement is persisted until the user explicitly completes that set.
  PerformedSet _visibleStrengthSet(Exercise exercise) => previewStrengthSet(
    exercise,
    ordinal: _done + 1,
    completedSets: _performedSets,
    draft: _setDrafts[exercise.id],
  );

  String _strengthSummary(Exercise exercise) {
    if (_restingOnCurrent || _done >= exercise.completionCount) {
      final ordinal = _currentSetIndex + 1;
      final completed = _performedSets
          .where(
            (set) =>
                set.exerciseId == exercise.id &&
                !set.timed &&
                set.ordinal == ordinal,
          )
          .firstOrNull;
      return completed == null
          ? 'Valores não informados'
          : performedSetDetails(completed);
    }
    return performedSetDetails(_visibleStrengthSet(exercise));
  }

  Future<void> _editSetData() async {
    if (_sessionActionBlocked ||
        _restingOnCurrent ||
        _done >= _exercise.completionCount) {
      return;
    }
    final exercise = _exercise;
    final ordinal = _done + 1;
    final entry = editPerformedSet(
      context,
      exercise: exercise,
      ordinal: ordinal,
      draft: exercise.isTimed
          ? _setDrafts[exercise.id]
          : _visibleStrengthSet(exercise),
      suggestion: exercise.isTimed
          ? null
          : latestMeasuredLoad(
              widget.store.data.history,
              workoutId: _workout.id,
              exerciseId: exercise.id,
              before: _started,
            ),
    );
    _sessionOverlay = entry.then<void>((_) {});
    final draft = await entry;
    _sessionOverlay = null;
    if (!mounted ||
        draft == null ||
        _finished ||
        _finishing ||
        _exercise.id != exercise.id ||
        _done + 1 != ordinal) {
      return;
    }
    setState(() => _setDrafts[exercise.id] = draft);
    _persist();
  }

  Future<void> _editCurrentWorkout() async {
    if (_sessionActionBlocked) return;
    final editor = _showWorkoutEditor(context, widget.store, _workout);
    _sessionOverlay = editor;
    await editor;
    _sessionOverlay = null;
    if (!mounted || _finishing) return;
    final edited = widget.store.data.workouts.firstWhere(
      (workout) => workout.id == _workout.id,
      orElse: () => _workout,
    );
    final previous = _workout.exercises;
    final current = previous[_exerciseIndex];
    final reconciliation = reconcileSessionWorkout(
      _workout,
      _completed,
      edited,
    );
    final updated = reconciliation.workout;
    final nextById = {
      for (final exercise in updated.exercises) exercise.id: exercise,
    };
    final restOrigin = _restOrigin;
    final updatedOrigin = nextById[_restExerciseId];
    if (restOrigin != null &&
        (updatedOrigin == null ||
            restOrigin.isTimed != updatedOrigin.isTimed)) {
      _endRestNotification('cancelRestFinished');
      _restEndsAt = null;
      _restRemaining = 0;
      _restExerciseId = null;
    }
    for (final old in previous) {
      final next = nextById[old.id];
      if (next == null || old.durationSeconds != next.durationSeconds) {
        _timedDeadlines.remove(old.id);
        _setDrafts.remove(old.id);
        _startedExerciseIds.remove(old.id);
      }
      if (next == null || old.isTimed != next.isTimed) {
        _setDrafts.remove(old.id);
        _startedExerciseIds.remove(old.id);
        _beforeCheck.remove(old.id);
      }
    }
    final completed = reconciliation.completed;
    for (final (index, exercise) in updated.exercises.indexed) {
      final draft = _setDrafts[exercise.id];
      if (draft != null &&
          (draft.ordinal != completed[index] + 1 ||
              completed[index] >= exercise.completionCount)) {
        _setDrafts.remove(exercise.id);
      }
      if (completed[index] >= exercise.completionCount) {
        _timedDeadlines.remove(exercise.id);
      }
      final before = _beforeCheck[exercise.id];
      if (before != null &&
          (completed[index] < exercise.completionCount ||
              before >= exercise.completionCount)) {
        _beforeCheck.remove(exercise.id);
      }
    }
    final currentIndex = updated.exercises.indexWhere(
      (exercise) => exercise.id == current.id,
    );
    setState(() {
      _actionRevision++;
      _workout = updated;
      _completed = completed;
      if (currentIndex >= 0 &&
          ((_restRemaining > 0 && _restExerciseId == current.id) ||
              completed[currentIndex] <
                  updated.exercises[currentIndex].completionCount)) {
        _exerciseIndex = currentIndex;
      } else {
        final pendingIndex = updated.exercises.indexed
            .where((item) => completed[item.$1] < item.$2.completionCount)
            .firstOrNull
            ?.$1;
        _exerciseIndex = pendingIndex ?? 0;
        _showList = pendingIndex == null;
      }
    });
    _persist();
    if (reconciliation.deferred && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Séries já realizadas foram mantidas. Alterações incompatíveis da ficha valem no próximo treino.',
          ),
        ),
      );
    }
  }

  int? get _nextPending {
    for (var offset = 1; offset < _completed.length; offset++) {
      final index = (_exerciseIndex + offset) % _completed.length;
      if (_completed[index] < _workout.exercises[index].completionCount) {
        return index;
      }
    }
    return null;
  }

  // Rest belongs to the completed set, not the screen being viewed.
  void _completeRestProgress() {
    final wasCurrent = _restExerciseId == _exercise.id;
    _actionRevision++;
    _restEndsAt = null;
    _restRemaining = 0;
    _restExerciseId = null;
    if (_allExercisesDone) {
      _finished = widget.visible && !_waitForWorkoutFinish;
    } else if (wasCurrent) {
      _advanceAfterRest();
    }
  }

  void _advanceAfterRest() {
    if (_done < _exercise.completionCount) return;
    final next = _nextPending;
    if (next == null) {
      _finished = !_waitForWorkoutFinish;
    } else {
      _exerciseIndex = next;
    }
  }

  void _recordSet(
    Exercise exercise,
    int ordinal, {
    PerformedSet? draft,
    int? seconds,
  }) {
    _performedSets.removeWhere(
      (set) =>
          set.exerciseId == exercise.id &&
          set.timed == exercise.isTimed &&
          set.ordinal == ordinal,
    );
    _performedSets.add(
      PerformedSet(
        exerciseId: exercise.id,
        name: exercise.name,
        focus: exercise.focus,
        ordinal: ordinal,
        timed: exercise.isTimed,
        measured: draft?.hasValues == true || seconds != null,
        weight: draft?.weight,
        reps: draft?.reps,
        seconds: draft?.seconds ?? seconds,
        speed: draft?.speed,
      ),
    );
  }

  Future<void> _completeSetFromScreen() async {
    if (_sessionActionBlocked ||
        _waitingToStart ||
        _restingOnCurrent ||
        _setTransitionBlocked) {
      return;
    }
    if (!_lastSetOfWorkout) {
      _markSet(confirmVisibleValues: true);
      return;
    }
    final exerciseId = _exercise.id;
    final done = _done;
    final completedAt = _now();
    final values = _exercise.isTimed ? '' : '\n${_strengthSummary(_exercise)}';
    final confirmation = showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Concluir o treino?'),
        content: Text(
          'Você concluiu a última série? Confirme para encerrar o treino.'
          '$values',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Continuar treino'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Confirmar conclusão'),
          ),
        ],
      ),
    );
    _sessionOverlay = confirmation.then<void>((_) {});
    final confirmed = await confirmation;
    _sessionOverlay = null;
    if (!mounted ||
        confirmed != true ||
        _finished ||
        _finishing ||
        _exercise.id != exerciseId ||
        _done != done ||
        !_lastSetOfWorkout) {
      return;
    }
    _markSet(completedAt: completedAt, confirmVisibleValues: true);
  }

  void _markSet({DateTime? completedAt, bool confirmVisibleValues = false}) {
    if (_sessionActionBlocked ||
        _waitingToStart ||
        _setTransitionBlocked ||
        _restingOnCurrent ||
        _done >= _exercise.completionCount) {
      return;
    }
    // Completing a set on a different exercise replaces the old alarm.
    if (_restEndsAt != null) {
      _endRestNotification('cancelRestFinished');
    }
    final finishesWorkout = _lastSetOfWorkout;
    final lastTimedSet =
        _exercise.isTimed && _done + 1 == _exercise.completionCount;
    final restSeconds = finishesWorkout || lastTimedSet
        ? 0
        : _exercise.restSeconds;
    final timerDeadline = _timedDeadlines.remove(_exercise.id);
    final visible = confirmVisibleValues && !_exercise.isTimed
        ? _visibleStrengthSet(_exercise)
        : null;
    final now = completedAt ?? _now();
    _lastActivity = now;
    setState(() {
      _actionRevision++;
      _recordSet(
        _exercise,
        _done + 1,
        draft: _setDrafts.remove(_exercise.id) ?? visible,
        seconds: measuredTimedSeconds(
          deadline: timerDeadline,
          completedAt: now,
          plannedSeconds: _exercise.durationSeconds,
        ),
      );
      _completed[_exerciseIndex] = _done + 1;
      _restEndsAt = null;
      _restRemaining = 0;
      _restExerciseId = null;
      if (finishesWorkout) {
        _finished = true;
        _waitForWorkoutFinish = false;
      } else if (restSeconds > 0) {
        _restExerciseId = _exercise.id;
        _restEndsAt = now.add(Duration(seconds: restSeconds));
        _restRemaining = restSeconds;
      } else {
        _blockSetUntil = now.add(const Duration(milliseconds: 300));
        _advanceAfterRest();
      }
    });
    final deadline = _restEndsAt;
    if (deadline != null) {
      final id = '${deadline.microsecondsSinceEpoch}-${++_nextRestId}';
      _restNotificationId = id;
      unawaited(_scheduleRestNotification(id, deadline));
    }
    if (_finished) {
      unawaited(_finish(endedAt: now));
    } else {
      _persist();
    }
  }

  void _extendRest() {
    if (_finished ||
        _finishing ||
        _restExtension != null ||
        _minimizing ||
        _sessionOverlay != null) {
      return;
    }
    final previous = _restEndsAt;
    final now = _now();
    if (previous == null || !previous.isAfter(now)) {
      _refreshClock();
      return;
    }
    final extended = previous.add(const Duration(seconds: 15));
    final cap = now.add(const Duration(hours: 1));
    final deadline = extended.isAfter(cap) ? cap : extended;
    if (!deadline.isAfter(previous)) return;

    final pending = _saveRestExtension(deadline);
    setState(() {
      _restExtension = pending;
    });
    unawaited(
      pending.whenComplete(() {
        if (!mounted) return;
        setState(() => _restExtension = null);
        _refreshClock();
      }),
    );
  }

  Future<void> _saveRestExtension(DateTime deadline) async {
    final id = _restNotificationId;
    final wasScheduled = _restNotificationScheduled;
    try {
      final prefs = await SharedPreferences.getInstance();
      final schedule =
          !kIsWeb &&
          id != null &&
          (prefs.getBool(AppSettings.notificationsKey) ?? false);
      // The widget reads the very same atomically saved session snapshot.
      await widget.store.saveActiveSession(
        _sessionSnapshot(restOverride: deadline, alarmOverride: schedule),
      );
      if (!mounted) return;
      setState(() {
        _restEndsAt = deadline;
        final remaining = deadline.difference(_now()).inMicroseconds;
        _restRemaining = (remaining / Duration.microsecondsPerSecond)
            .ceil()
            .clamp(1, 3600)
            .toInt();
        _restNotificationScheduled = schedule;
      });
      if (schedule) {
        // Scheduling with the same ID replaces the previous pending alarm.
        await _sendRestCommand('scheduleRestFinished', {
          'id': id,
          'deadline': deadline.millisecondsSinceEpoch,
        });
      } else if (wasScheduled && id != null) {
        await _cancelRestAlarm(id);
      }
    } catch (error) {
      _sessionSaveWarning(error);
    }
  }

  void _skipRest() {
    if (_sessionActionBlocked || _restRemaining == 0) return;
    _endRestNotification('cancelRestFinished');
    setState(() {
      _blockSetUntil = _now().add(const Duration(milliseconds: 300));
      _completeRestProgress();
    });
    if (_finished) {
      unawaited(_finish());
    } else {
      _persist();
    }
  }

  Future<void> _scheduleRestNotification(String id, DateTime deadline) async {
    if (kIsWeb) return;
    final preferences = await SharedPreferences.getInstance();
    if (_restExtension != null ||
        _restEndsAt != deadline ||
        _restNotificationId != id ||
        !(preferences.getBool('miau_notifications_enabled') ?? false)) {
      return;
    }
    _restNotificationScheduled = true;
    _persist();
    await _sendRestCommand('scheduleRestFinished', {
      'id': id,
      'deadline': deadline.millisecondsSinceEpoch,
    });
  }

  void _endRestNotification(String method) {
    final id = _restNotificationId;
    _restNotificationId = null;
    if (id != null && _restNotificationScheduled) {
      _restNotificationScheduled = false;
      unawaited(_sendRestCommand(method, {'id': id}));
    }
  }

  Future<void> _finish({DateTime? endedAt}) async {
    if (_finishing) return;
    setState(() => _finishing = true);
    if (_supportsWorkoutNotification && _allExercisesDone) {
      _workoutNoticeState = null;
      unawaited(_sendRestCommand('cancelWorkoutStatus', {}));
    }
    var end = endedAt ?? _now();
    await _sessionOverlay;
    if (!mounted) return;
    // Keep the session recoverable until the rating is accepted or skipped.
    // Returning from this dialog must not insert anything in the history.
    try {
      await widget.store.saveActiveSession(_sessionSnapshot());
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _finishing = false;
        _finished = false;
      });
      _sessionSaveWarning(error);
      _startClock();
      return;
    }
    if (!mounted) return;
    final lastActivity = _lastActivity;
    if (lastActivity != null &&
        end.difference(lastActivity) > const Duration(minutes: 30)) {
      final untilLast = await _askSessionEnd(lastActivity, end);
      if (!mounted) return;
      if (untilLast == null) {
        setState(() => _finishing = false);
        _startClock();
        return;
      }
      if (untilLast) end = lastActivity;
    }
    if (end.difference(_started) < const Duration(minutes: 10)) {
      final save = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Miau! Seu treino foi muito curtinho.'),
          content: const Text(
            'Deseja salvá-lo no histórico ou apagar esta sessão?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Continuar treino'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Apagar sessão'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Salvar no histórico'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      if (save == null) {
        setState(() {
          _finishing = false;
          _finished = false;
        });
        _startClock();
        _persist();
        return;
      }
      if (!save) {
        _clock?.cancel();
        _endRestNotification('cancelRestFinished');
        try {
          await widget.store.clearActiveSession();
        } catch (_) {
          if (!mounted) return;
          setState(() {
            _finishing = false;
            _finished = false;
            _showList = true;
          });
          _startClock();
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Não foi possível descartar a sessão. Tente novamente.',
              ),
            ),
          );
          return;
        }
        if (mounted) widget.onClose();
        return;
      }
    }
    final evaluation = await _showWorkoutRating(context, finishing: true);
    if (!mounted) return;
    if (evaluation == null) {
      setState(() {
        _finished = false;
        _finishing = false;
        _showList = false;
        _waitForWorkoutFinish = _allExercisesDone;
      });
      _refreshClock();
      _startClock();
      _persist();
      return;
    }
    final rating = evaluation.rating;
    _clock?.cancel();
    _endRestNotification('cancelRestFinished');
    final minutes = _durationMinutes(end);
    final record = WorkoutRecord(
      name: _workout.name,
      workoutId: _workout.id,
      date: _started,
      id: _sessionId,
      minutes: minutes,
      muscleGroups: _trainedMuscleGroups.toList(),
      performedExercises: {
        for (final set in _performedSets) set.name,
        for (var i = 0; i < _completed.length; i++)
          if (_completed[i] > 0) _workout.exercises[i].name,
      }.toList(),
      performedSets: [..._performedSets],
      weeklyPlan: widget.weeklyPlan,
      rating: rating,
      completedWorkout:
          _workout.exercises.isNotEmpty &&
          List.generate(
            _completed.length,
            (i) => _completed[i] >= _workout.exercises[i].completionCount,
          ).every((done) => done),
    );
    final alreadySaved = widget.store.data.history.any(
      (item) => item.id == record.id,
    );
    try {
      await widget.store.addRecord(record);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _finishing = false;
        _finished = false;
        _showList = true;
      });
      _startClock();
      _persist();
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Não foi possível salvar o treino. Seu progresso continua aberto; tente finalizar novamente.',
          ),
        ),
      );
      return;
    }
    if (isAndroidPlatform) {
      unawaited(_sendRestCommand('cancelWorkoutStatus', {}));
    }
    final newAwards = alreadySaved
        ? const <Achievement>[]
        : achievementsUnlockedByWorkout(widget.store.data, record);
    try {
      await widget.store.clearActiveSession();
    } catch (_) {
      // The record is durable and has a stable ID; do not create it twice.
      widget.store.forgetSavedSession(record.id);
    }
    await _sessionOverlay;
    if (!mounted) return;
    final shareRecord = WorkoutRecord(
      id: record.id,
      workoutId: record.workoutId,
      completedWorkout: record.completedWorkout,
      name: record.name,
      date: record.date,
      minutes: record.minutes,
      muscleGroups: record.muscleGroups,
      rating: rating,
    );
    await showWorkoutShareDialog(
      context,
      shareRecord,
      widget.store.gender,
      justFinished: true,
    );
    if (!mounted) return;
    await showUnlockedAchievements(context, newAwards);
    if (mounted) widget.onClose();
  }

  /// Asks how to count a session left open long after the last set.
  /// Returns true to end at [lastActivity], false to keep [end], null to
  /// go back to the workout.
  Future<bool?> _askSessionEnd(DateTime lastActivity, DateTime end) {
    final time = MaterialLocalizations.of(
      context,
    ).formatTimeOfDay(TimeOfDay.fromDateTime(lastActivity));
    final untilLast = _durationMinutes(lastActivity);
    final total = _durationMinutes(end);
    return showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Até quando foi o treino?'),
        content: Text(
          'A última série foi marcada às $time. Quer salvar o treino até lá '
          '($untilLast min) ou com o tempo total ($total min)?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Voltar ao treino'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text('$total min'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text('Até às $time'),
          ),
        ],
      ),
    );
  }

  int _elapsedAt(DateTime now) =>
      math.max(0, now.difference(_started).inSeconds);

  Widget _elapsedClock({TextStyle? style}) => ValueListenableBuilder<int>(
    key: const ValueKey('session-elapsed-clock'),
    valueListenable: _elapsedSeconds,
    builder: (_, seconds, _) => Text(_formatTime(seconds), style: style),
  );

  String _formatTime(int totalSeconds) {
    final minutes = (totalSeconds ~/ 60).toString().padLeft(2, '0');
    final seconds = (totalSeconds % 60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  void _toggleDetails() {
    if (_sessionActionBlocked) return;
    setState(() => _showDetails = !_showDetails);
    _persist();
  }

  void _toggleExerciseSheet() {
    if (_sessionActionBlocked) return;
    setState(() {
      _expandedExerciseId = _expandedExerciseId == _exercise.id
          ? null
          : _exercise.id;
    });
    _persist();
  }

  void _sessionBack() {
    if (_sessionActionBlocked) return;
    if (_showList) {
      unawaited(_minimizeWorkout());
    } else if (_expandedExerciseId == _exercise.id) {
      setState(() => _expandedExerciseId = null);
      _persist();
    } else {
      setState(() => _showList = true);
      _persist();
    }
  }

  void _toggleExercise(int index, bool checked) {
    if (_sessionActionBlocked) return;
    final exercise = _workout.exercises[index];
    if (checked == (_completed[index] >= exercise.completionCount)) return;
    setState(() {
      _actionRevision++;
      if (checked) {
        _lastActivity = _now();
        _timedDeadlines.remove(exercise.id);
        final draft = _setDrafts.remove(exercise.id);
        _beforeCheck[exercise.id] = _completed[index];
        for (
          var ordinal = _completed[index] + 1;
          ordinal <= exercise.completionCount;
          ordinal++
        ) {
          _recordSet(
            exercise,
            ordinal,
            draft: draft?.ordinal == ordinal ? draft : null,
          );
        }
        _completed[index] = exercise.completionCount;
      } else {
        final beforeCheck = _beforeCheck.remove(exercise.id);
        final completed = (beforeCheck ?? 0)
            .clamp(0, exercise.completionCount - 1)
            .toInt();
        _completed[index] = completed;
        if (completed == 0) {
          _startedExerciseIds.remove(exercise.id);
          _timedDeadlines.remove(exercise.id);
        }
        if (beforeCheck != null) {
          // The checklist only promotes the draft of the first pending set.
          final draft = _performedSets
              .where(
                (set) =>
                    set.exerciseId == exercise.id &&
                    set.timed == exercise.isTimed &&
                    set.ordinal == completed + 1 &&
                    set.measured &&
                    set.hasValues,
              )
              .firstOrNull;
          if (draft != null) _setDrafts[exercise.id] = draft;
        }
        _performedSets.removeWhere(
          (set) =>
              set.exerciseId == exercise.id &&
              set.timed == exercise.isTimed &&
              set.ordinal > completed,
        );
      }
      if (!checked &&
          _restRemaining > 0 &&
          exercise.id == _restExerciseId &&
          _completed[index] == 0) {
        _endRestNotification('cancelRestFinished');
        _restEndsAt = null;
        _restRemaining = 0;
        _restExerciseId = null;
      }
    });
    _persist();
  }

  Future<void> _redoExercise() async {
    if (_finished ||
        _finishing ||
        _restExtension != null ||
        _sessionOverlay != null ||
        _done < _exercise.completionCount) {
      return;
    }
    final id = _exercise.id;
    final confirmation = showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Refazer exercício?'),
        content: const Text(
          'As séries deste exercício serão zeradas. O restante do treino será mantido.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Refazer'),
          ),
        ],
      ),
    );
    _sessionOverlay = confirmation.then<void>((_) {});
    final confirmed = await confirmation;
    _sessionOverlay = null;
    if (!mounted ||
        confirmed != true ||
        _finished ||
        _finishing ||
        _exercise.id != id) {
      return;
    }
    if (_restExerciseId == id) {
      _endRestNotification('cancelRestFinished');
      _restEndsAt = null;
      _restRemaining = 0;
      _restExerciseId = null;
    }
    setState(() {
      _actionRevision++;
      _completed[_exerciseIndex] = 0;
      _startedExerciseIds.remove(id);
      _performedSets.removeWhere(
        (set) => set.exerciseId == id && set.timed == _exercise.isTimed,
      );
      _setDrafts.remove(id);
      _timedDeadlines.remove(id);
      _beforeCheck.remove(id);
      _waitForWorkoutFinish = false;
      _blockSetUntil = null;
    });
    _persist();
  }

  double _swipeDistance = 0;

  void _selectExercise(int index) {
    if (_sessionActionBlocked) return;
    setState(() {
      _actionRevision++;
      _exerciseIndex = index;
      _showList = false;
      _showDetails = false;
      _expandedExerciseId = null;
    });
    _persist();
  }

  Widget _compactRest(BuildContext context) => Card(
    key: const ValueKey('session-shared-rest'),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      child: Row(
        children: [
          const Icon(Icons.timer_outlined),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _clockValue(
                  () => Text('Descanso · ${_formatTime(_restRemaining)}'),
                ),
                if (_restOrigin case final origin?)
                  Text(
                    'Após ${origin.name}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelMedium,
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: '+15 s',
            onPressed: _restExtension == null ? _extendRest : null,
            icon: const Icon(Icons.more_time_rounded),
          ),
          IconButton(
            tooltip: 'Pular descanso',
            onPressed: _restExtension == null ? _skipRest : null,
            icon: const Icon(Icons.skip_next_rounded),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final media = _media;
    final active =
        media != null &&
        widget.visible &&
        !_showList &&
        !_finished &&
        !_minimizing &&
        ModalRoute.of(context)?.isActive == true;
    if (media != null && active != _mediaRouteActive) {
      _mediaRouteActive = active;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _mediaRouteActive == active) {
          media.setRouteActive(active);
        }
      });
    }
    return WorkoutScreenAwake(
      active: widget.visible && !_finished && !_finishing && !_minimizing,
      child: media == null
          ? _sessionRoute(context)
          : AnimatedBuilder(
              animation: media,
              builder: (context, _) => _sessionRoute(context),
            ),
    );
  }

  Widget _sessionRoute(BuildContext context) => PopScope(
    canPop: !widget.visible,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && widget.visible) _sessionBack();
    },
    child: _minimizing
        ? const Scaffold(body: Center(child: CircularProgressIndicator()))
        : _buildSession(context),
  );

  Widget _buildSession(BuildContext context) {
    if (_showList) {
      return Scaffold(
        appBar: AppBar(
          leading: BackButton(onPressed: _sessionBack),
          title: Text(_workout.name),
          actions: [
            IconButton(
              tooltip: 'Minimizar treino',
              onPressed: _sessionActionBlocked ? null : _minimizeWorkout,
              icon: const Icon(Icons.keyboard_arrow_down_rounded),
            ),
            Padding(
              padding: const EdgeInsets.only(right: 16),
              child: _elapsedClock(),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: FilledButton.icon(
            onPressed: _finishing ? null : () => _confirmFinish(context),
            icon: const Icon(Icons.check_rounded),
            label: const Text('Finalizar treino'),
          ),
        ),
        body: SafeArea(
          child: Column(
            children: [
              if (_restRemaining > 0)
                Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
                  child: _compactRest(context),
                ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: _workout.exercises.length,
                  itemBuilder: (_, index) {
                    final item = _workout.exercises[index];
                    final done = _completed[index] >= item.completionCount;
                    return Card(
                      child: ListTile(
                        leading: Icon(
                          Icons.pets_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        title: Text(item.name),
                        subtitle: Text(
                          item.isTimed
                              ? '${item.focus} · ${item.timedSummary}'
                                    '${item.showsSets ? '\n${_completed[index]}/${item.completionCount} séries' : ''}'
                              : '${item.focus} · ${_completed[index]}/${item.completionCount} séries',
                        ),
                        trailing: Semantics(
                          label: 'Exercício feito: ${item.name}',
                          child: Switch.adaptive(
                            value: done,
                            onChanged: _finishing
                                ? null
                                : (value) => _toggleExercise(index, value),
                          ),
                        ),
                        onTap: _finishing ? null : () => _selectExercise(index),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    }
    if (_workout.exercises.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Treino')),
        body: const Center(child: Text('Adicione um exercício para começar.')),
      );
    }
    final exercise = _exercise;
    final resting = _restingOnCurrent;
    final waiting = _waitingToStart;
    final actionRevision = _actionRevision;
    final media = _media;
    final showMedia = media?.visible == true;
    final sheetExpanded = _expandedExerciseId == exercise.id;
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final background = dark ? const Color(0xFF271B26) : const Color(0xFFFFEEF3);
    final workoutFill = dark
        ? const Color(0xFF502739)
        : const Color(0xFFFBD0DE);
    final exerciseFill = dark
        ? const Color(0xFF3E2434)
        : const Color(0xFFFFDBE7);
    final accent = dark ? const Color(0xFFFFA8C8) : const Color(0xFFA91D51);
    return Scaffold(
      backgroundColor: background,
      appBar: AppBar(
        leading: BackButton(onPressed: _sessionBack),
        backgroundColor: background,
        foregroundColor: accent,
        titleSpacing: 0,
        title: Row(
          children: [
            Expanded(
              child: Text(
                _workout.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const Icon(Icons.timer_outlined, size: 18),
            const SizedBox(width: 4),
            _elapsedClock(
              style: theme.textTheme.labelLarge?.copyWith(
                fontFeatures: const [ui.FontFeature.tabularFigures()],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Minimizar treino',
            onPressed: _sessionActionBlocked ? null : _minimizeWorkout,
            icon: const Icon(Icons.keyboard_arrow_down_rounded),
          ),
          IconButton(
            tooltip: 'Detalhes do treino',
            icon: const Icon(Icons.tune_rounded),
            onPressed: _toggleDetails,
          ),
          IconButton(
            tooltip: 'Finalizar treino',
            onPressed: () => _confirmFinish(context),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 4, 16, 12),
        child: Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 488),
            child: Row(
              children: [
                IconButton.filledTonal(
                  tooltip: 'Exercício anterior',
                  onPressed: !_finished && !_finishing && _exerciseIndex > 0
                      ? () => _selectExercise(_exerciseIndex - 1)
                      : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                const SizedBox(width: 8),
                if (!resting && _done >= exercise.completionCount)
                  Expanded(
                    child: Row(
                      children: [
                        Expanded(
                          child: FilledButton(
                            onPressed: null,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 68),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                            ),
                            child: const Text(
                              'Exercício\nconcluído',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: FilledButton(
                            onPressed:
                                _finished ||
                                    _finishing ||
                                    _restExtension != null
                                ? null
                                : _redoExercise,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size(0, 68),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 4,
                              ),
                              backgroundColor: const Color(0xFFAE2457),
                              foregroundColor: Colors.white,
                            ),
                            child: const Text(
                              'Refazer\nexercício',
                              textAlign: TextAlign.center,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  Expanded(
                    child: FilledButton.icon(
                      onPressed:
                          _finished ||
                              _finishing ||
                              _restExtension != null ||
                              (!resting && _done >= exercise.completionCount)
                          ? null
                          : () {
                              if (actionRevision != _actionRevision) return;
                              if (resting) {
                                _skipRest();
                              } else if (waiting) {
                                _startExercise();
                              } else {
                                _completeSetFromScreen();
                              }
                            },
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 68),
                        backgroundColor: const Color(0xFFAE2457),
                        foregroundColor: Colors.white,
                      ),
                      icon: Icon(
                        resting
                            ? Icons.skip_next_rounded
                            : waiting
                            ? Icons.play_arrow_rounded
                            : Icons.check_rounded,
                      ),
                      label: Text(
                        _primaryActionLabel,
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                const SizedBox(width: 8),
                IconButton.filledTonal(
                  tooltip: 'Próximo exercício',
                  onPressed:
                      !_finished &&
                          !_finishing &&
                          _exerciseIndex + 1 < _workout.exercises.length
                      ? () => _selectExercise(_exerciseIndex + 1)
                      : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: LayoutBuilder(
              builder: (context, viewport) {
                // Retain the same exercise tree; make room for the player by
                // narrowing existing gaps before allowing the body to scroll.
                final condensed = showMedia && viewport.maxHeight < 690;
                final tight = showMedia && viewport.maxHeight < 540;
                final inlineTimer =
                    tight &&
                    viewport.maxWidth >= 350 &&
                    MediaQuery.textScalerOf(context).scale(20) <= 23;
                double gap(double normal) =>
                    normal *
                    (tight
                        ? .36
                        : condensed
                        ? .68
                        : 1);
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Flexible(
                      child: ListView(
                        key: const ValueKey('session-exercise-content'),
                        shrinkWrap: true,
                        padding: EdgeInsets.fromLTRB(16, gap(8), 16, gap(12)),
                        children: [
                          GestureDetector(
                            behavior: HitTestBehavior.translucent,
                            onHorizontalDragStart: (_) => _swipeDistance = 0,
                            onHorizontalDragUpdate: (details) {
                              _swipeDistance += details.primaryDelta ?? 0;
                            },
                            onHorizontalDragCancel: () => _swipeDistance = 0,
                            onHorizontalDragEnd: (details) {
                              final distance = _swipeDistance;
                              _swipeDistance = 0;
                              if (_finished ||
                                  _finishing ||
                                  _sessionOverlay != null) {
                                return;
                              }
                              if (distance.abs() < 48) return;
                              final next =
                                  _exerciseIndex + (distance < 0 ? 1 : -1);
                              if (next >= 0 &&
                                  next < _workout.exercises.length) {
                                _selectExercise(next);
                              }
                            },
                            child: Card(
                              key: const ValueKey('session-exercise-card'),
                              margin: EdgeInsets.zero,
                              color: context.workoutCard,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(28),
                              ),
                              child: Padding(
                                padding: EdgeInsets.all(gap(16)),
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    Text(
                                      exercise.name,
                                      textAlign: TextAlign.center,
                                      style: theme.textTheme.headlineSmall,
                                    ),
                                    SizedBox(height: gap(6)),
                                    Text(
                                      exercise.isTimed
                                          ? exercise.timedSummary
                                          : '${exercise.sets} séries  ·  ${exercise.restSeconds}s de descanso',
                                      textAlign: TextAlign.center,
                                    ),
                                    SizedBox(height: gap(12)),
                                    Center(
                                      child: ExerciseIllustration(
                                        exerciseName: exercise.name,
                                        height: tight
                                            ? 46
                                            : condensed
                                            ? 80
                                            : 116,
                                      ),
                                    ),
                                    if (waiting)
                                      Text(
                                        'Aguardando início',
                                        textAlign: TextAlign.center,
                                        style: theme.textTheme.labelMedium,
                                      ),
                                    SizedBox(height: gap(waiting ? 4 : 12)),
                                    if (_restRemaining > 0 && !resting)
                                      _compactRest(context),
                                    if (exercise.isTimed &&
                                        !resting &&
                                        _done < exercise.completionCount)
                                      _buildTimedExercise(
                                        exercise,
                                        condensed: tight,
                                        inline: inlineTimer,
                                      ),
                                    if (!exercise.isTimed) ...[
                                      Builder(
                                        builder: (context) {
                                          final editable =
                                              !_sessionActionBlocked &&
                                              !resting &&
                                              _done < exercise.completionCount;
                                          final summary = _strengthSummary(
                                            exercise,
                                          );
                                          return Semantics(
                                            button: editable,
                                            enabled: editable,
                                            label: editable
                                                ? 'Editar carga e repetições: $summary'
                                                : summary,
                                            child: Material(
                                              color: editable
                                                  ? exerciseFill
                                                  : Colors.transparent,
                                              shape: RoundedRectangleBorder(
                                                borderRadius:
                                                    BorderRadius.circular(14),
                                                side: editable
                                                    ? BorderSide(
                                                        color: accent
                                                            .withValues(
                                                              alpha: 0.35,
                                                            ),
                                                      )
                                                    : BorderSide.none,
                                              ),
                                              clipBehavior: Clip.antiAlias,
                                              child: InkWell(
                                                key: const ValueKey(
                                                  'session-strength-values',
                                                ),
                                                onTap: editable
                                                    ? _editSetData
                                                    : null,
                                                child: Padding(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 14,
                                                        vertical: 10,
                                                      ),
                                                  child: Row(
                                                    mainAxisAlignment:
                                                        MainAxisAlignment
                                                            .center,
                                                    children: [
                                                      Flexible(
                                                        child: Text(
                                                          summary,
                                                          textAlign:
                                                              TextAlign.center,
                                                          style: theme
                                                              .textTheme
                                                              .titleMedium,
                                                        ),
                                                      ),
                                                      if (editable) ...[
                                                        const SizedBox(
                                                          width: 8,
                                                        ),
                                                        Icon(
                                                          Icons.edit_outlined,
                                                          size: 18,
                                                          color: accent,
                                                        ),
                                                      ],
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            ),
                                          );
                                        },
                                      ),
                                    ],
                                    if (exercise.showsSets) ...[
                                      SizedBox(height: gap(8)),
                                      Wrap(
                                        key: const ValueKey('session-sets'),
                                        alignment: WrapAlignment.center,
                                        spacing: gap(
                                          exercise.completionCount > 6 ? 4 : 6,
                                        ),
                                        runSpacing: gap(
                                          exercise.completionCount > 6 ? 4 : 6,
                                        ),
                                        children: List.generate(
                                          exercise.completionCount,
                                          (index) {
                                            final active =
                                                !_finished &&
                                                (resting
                                                    ? index == _done - 1
                                                    : index == _done);
                                            final marker = _SessionSetMarker(
                                              key: ValueKey((
                                                _exerciseIndex,
                                                index,
                                              )),
                                              number: index + 1,
                                              active: active,
                                              resting: active && resting,
                                              waiting: active && waiting,
                                              completed:
                                                  index < _done && !active,
                                            );
                                            final count =
                                                exercise.completionCount;
                                            final dimension = count > 6
                                                ? (tight
                                                      ? 44.0
                                                      : condensed
                                                      ? 50.0
                                                      : 54.0)
                                                : count > 4
                                                ? (tight
                                                      ? 48.0
                                                      : condensed
                                                      ? 56.0
                                                      : 62.0)
                                                : (tight
                                                      ? 56.0
                                                      : condensed
                                                      ? 66.0
                                                      : 78.0);
                                            return SizedBox.square(
                                              dimension: dimension,
                                              child: FittedBox(child: marker),
                                            );
                                          },
                                        ),
                                      ),
                                      SizedBox(height: gap(8)),
                                      if (resting)
                                        Container(
                                          padding: EdgeInsets.all(gap(14)),
                                          decoration: BoxDecoration(
                                            color: exerciseFill,
                                            borderRadius: BorderRadius.circular(
                                              20,
                                            ),
                                          ),
                                          child: Column(
                                            children: [
                                              Text(
                                                'Descanso',
                                                style:
                                                    theme.textTheme.titleMedium,
                                              ),
                                              Wrap(
                                                alignment: WrapAlignment.center,
                                                crossAxisAlignment:
                                                    WrapCrossAlignment.center,
                                                spacing: 8,
                                                children: [
                                                  _clockValue(
                                                    () => Text(
                                                      _formatTime(
                                                        _restRemaining,
                                                      ),
                                                      style: theme
                                                          .textTheme
                                                          .headlineLarge
                                                          ?.copyWith(
                                                            color: accent,
                                                            fontSize: tight
                                                                ? 32
                                                                : condensed
                                                                ? 38
                                                                : 46,
                                                            fontWeight:
                                                                FontWeight.w900,
                                                            fontFeatures: [
                                                              const ui.FontFeature.tabularFigures(),
                                                            ],
                                                          ),
                                                    ),
                                                  ),
                                                  OutlinedButton(
                                                    onPressed:
                                                        _restExtension == null
                                                        ? _extendRest
                                                        : null,
                                                    child: const Text('+15 s'),
                                                  ),
                                                ],
                                              ),
                                              Text(
                                                _restMessage,
                                                textAlign: TextAlign.center,
                                              ),
                                            ],
                                          ),
                                        )
                                      else if (!_finished && !exercise.isTimed)
                                        Align(
                                          child: Chip(
                                            label: Text(
                                              _done >= exercise.completionCount
                                                  ? 'Concluído'
                                                  : 'Em andamento',
                                            ),
                                            shape: const StadiumBorder(),
                                            labelStyle: const TextStyle(
                                              fontWeight: FontWeight.w800,
                                            ),
                                            side: BorderSide.none,
                                            backgroundColor: workoutFill,
                                          ),
                                        ),
                                      SizedBox(height: gap(6)),
                                      Text(
                                        'Série ${_currentSetIndex + 1} de ${exercise.completionCount}',
                                        textAlign: TextAlign.center,
                                      ),
                                    ],
                                    SizedBox(height: gap(12)),
                                    Wrap(
                                      alignment: WrapAlignment.center,
                                      spacing: 8,
                                      runSpacing: 8,
                                      children: [
                                        if (exercise.isTimed)
                                          OutlinedButton.icon(
                                            style: tight
                                                ? OutlinedButton.styleFrom(
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 10,
                                                        ),
                                                  )
                                                : null,
                                            onPressed:
                                                resting ||
                                                    _finished ||
                                                    _finishing ||
                                                    _done >=
                                                        exercise.completionCount
                                                ? null
                                                : _editSetData,
                                            icon: const Icon(
                                              Icons.edit_note_rounded,
                                            ),
                                            label: const Text('Dados da série'),
                                          ),
                                        OutlinedButton.icon(
                                          style: tight
                                              ? OutlinedButton.styleFrom(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 10,
                                                      ),
                                                )
                                              : null,
                                          onPressed: _toggleExerciseSheet,
                                          icon: const Icon(
                                            Icons.list_alt_rounded,
                                          ),
                                          label: Text(
                                            sheetExpanded
                                                ? 'Fechar ficha'
                                                : 'Ficha',
                                          ),
                                        ),
                                      ],
                                    ),
                                    if (sheetExpanded) ...[
                                      SizedBox(height: gap(12)),
                                      Container(
                                        key: const ValueKey(
                                          'session-exercise-sheet',
                                        ),
                                        padding: const EdgeInsets.all(14),
                                        decoration: BoxDecoration(
                                          color: exerciseFill,
                                          borderRadius: BorderRadius.circular(
                                            20,
                                          ),
                                        ),
                                        child: Text(
                                          _exerciseSheetSummary(exercise),
                                        ),
                                      ),
                                    ],
                                    if (exercise.isTimed)
                                      if (_setDrafts[exercise.id]
                                          case final draft?
                                          when !resting && draft.hasValues)
                                        Text(performedSetDetails(draft)),
                                    if (sheetExpanded || _showDetails) ...[
                                      SizedBox(height: gap(12)),
                                      OutlinedButton.icon(
                                        onPressed: _sessionActionBlocked
                                            ? null
                                            : _editCurrentWorkout,
                                        icon: const Icon(Icons.tune_rounded),
                                        label: const Text('Ajustar treino'),
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (showMedia)
                      Padding(
                        key: const ValueKey('session-media-layout'),
                        padding: EdgeInsets.fromLTRB(
                          tight ? 12 : 16,
                          0,
                          tight ? 12 : 16,
                          6,
                        ),
                        child: WorkoutMediaPlayer(
                          controller: media!,
                          compact: condensed,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }

  Widget _clockValue(Widget Function() build) => ValueListenableBuilder<int>(
    valueListenable: _elapsedSeconds,
    builder: (context, _, _) => build(),
  );

  Widget _buildTimedExercise(
    Exercise exercise, {
    required bool condensed,
    required bool inline,
  }) => _clockValue(() {
    final deadline = _timedDeadlines[exercise.id];
    final remaining = deadline == null
        ? exercise.durationSeconds
        : math.max(
            0,
            (deadline.difference(_now()).inMilliseconds / 1000).ceil(),
          );
    final timer = Text(
      _formatTime(remaining),
      style:
          (condensed
                  ? Theme.of(context).textTheme.headlineMedium
                  : Theme.of(context).textTheme.headlineLarge)
              ?.copyWith(fontFeatures: const [ui.FontFeature.tabularFigures()]),
    );
    if (_waitingToStart) return Center(child: timer);
    final stateRevision = _actionRevision;
    final start = TextButton.icon(
      onPressed: () {
        if (_sessionActionBlocked ||
            _actionRevision != stateRevision ||
            _exercise.id != exercise.id ||
            _restingOnCurrent ||
            _done >= exercise.completionCount) {
          return;
        }
        setState(() {
          _actionRevision++;
          _startTimedSet(exercise);
        });
        _persist();
      },
      icon: Icon(
        deadline == null ? Icons.play_arrow_rounded : Icons.restart_alt_rounded,
      ),
      label: Text(
        deadline == null ? 'Iniciar cronômetro' : 'Reiniciar cronômetro',
      ),
    );
    final completionLabel = Visibility(
      visible: remaining == 0,
      maintainSize: true,
      maintainAnimation: true,
      maintainState: true,
      child: const Text('Tempo concluído', textAlign: TextAlign.center),
    );
    if (inline) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              timer,
              Flexible(child: start),
            ],
          ),
          completionLabel,
        ],
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [timer, completionLabel, start],
    );
  });

  String _exerciseSheetSummary(Exercise exercise) {
    final details = exercise.isTimed
        ? exercise.timedSummary
        : '${exercise.sets} séries · ${exercise.restSeconds}s de descanso';
    return 'Exercício ${_exerciseIndex + 1} de ${_workout.exercises.length}\n'
        '${exercise.focus}\n$details';
  }

  Future<void> _confirmFinish(
    BuildContext context, {
    bool alwaysAsk = false,
  }) async {
    if (_sessionActionBlocked) return;
    if (!alwaysAsk &&
        _now().difference(_started) < const Duration(minutes: 10)) {
      await _finish();
      return;
    }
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
      _endRestNotification('cancelRestFinished');
      await _finish();
    }
  }
}

class _SessionSetMarker extends StatelessWidget {
  const _SessionSetMarker({
    super.key,
    required this.number,
    required this.active,
    required this.resting,
    required this.waiting,
    required this.completed,
  });

  final int number;
  final bool active;
  final bool resting;
  final bool waiting;
  final bool completed;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final dark = scheme.brightness == Brightness.dark;
    final restFill = dark ? const Color(0xFF542E68) : const Color(0xFFE9D1F8);
    final restInk = dark ? const Color(0xFFF0CCFF) : const Color(0xFF642785);
    final fill = resting
        ? restFill
        : active
        ? const Color(0xFFBD225E)
        : context.workoutTint;
    final ink = resting
        ? restInk
        : active
        ? Colors.white
        : scheme.onPrimaryContainer;
    final status = resting
        ? 'em descanso'
        : waiting
        ? 'aguardando início'
        : active
        ? 'em andamento'
        : completed
        ? 'concluída'
        : 'pendente';
    return Semantics(
      container: true,
      label: 'Série $number $status',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 78,
        child: Stack(
          alignment: Alignment.center,
          children: [
            if (active && !resting)
              Container(
                width: 68,
                height: 68,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.primary, width: 1.5),
                ),
              ),
            Container(
              width: 56,
              height: 56,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: fill, shape: BoxShape.circle),
              child: completed
                  ? Icon(Icons.check_rounded, size: 22, color: ink)
                  : Padding(
                      padding: const EdgeInsets.all(5),
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          '$number',
                          style: TextStyle(
                            color: ink,
                            fontSize: 29,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
            ),
            if (active)
              _SessionPaw(
                key: ValueKey((resting, waiting)),
                resting: resting,
                paused: waiting,
                color: resting ? restInk : scheme.primary,
              ),
          ],
        ),
      ),
    );
  }
}

class _SessionPaw extends StatefulWidget {
  const _SessionPaw({
    super.key,
    required this.resting,
    required this.paused,
    required this.color,
  });

  final bool resting;
  final bool paused;
  final Color color;

  @override
  State<_SessionPaw> createState() => _SessionPawState();
}

class _SessionPawState extends State<_SessionPaw>
    with SingleTickerProviderStateMixin {
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: Duration(milliseconds: widget.resting ? 2200 : 2600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (widget.paused ||
        MediaQuery.disableAnimationsOf(context) ||
        !TickerMode.valuesOf(context).enabled) {
      _motion.stop();
      _motion.value = 0;
    } else if (!_motion.isAnimating) {
      _motion.repeat();
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _motion,
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: context.workoutPaper,
          shape: BoxShape.circle,
        ),
        child: Padding(
          padding: const EdgeInsets.all(1),
          child: Icon(Icons.pets_rounded, size: 16, color: widget.color),
        ),
      ),
      builder: (context, child) {
        final phase = 2 * math.pi * _motion.value;
        final offset = widget.resting
            ? Offset(0, -28 - 2 * (1 - math.cos(phase)))
            : Offset(33 * math.sin(phase), -33 * math.cos(phase));
        return Transform.translate(
          offset: offset,
          child: Transform.rotate(
            angle: widget.resting ? 0.14 * math.sin(phase) : phase,
            child: child,
          ),
        );
      },
    );
  }
}

double? _parseExerciseWeight(String input) {
  final text = input.trim();
  if (text.isEmpty) return 0;
  final value = double.tryParse(text.replaceAll(',', '.'));
  return value != null && value.isFinite && value >= 0 ? value : null;
}

String _weightText(double value) =>
    NumberFormat('0.########', 'pt_BR').format(value);
