import 'dart:async';

import 'package:flutter/foundation.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

const workoutMediaPreferenceKey = 'miau_treino_media_player_enabled_v1';

/// Native calls only. There is no cloud or workout store dependency.
abstract interface class WorkoutMediaBridge {
  bool get supported;
  Future<bool> hasAccess();
  Future<bool> openAccessSettings();
  Stream<Object?> get states;
  Future<bool> command(String id, String action, {int? positionMs});
  Future<bool> selectSession(String id);
}

class AndroidWorkoutMediaBridge implements WorkoutMediaBridge {
  const AndroidWorkoutMediaBridge();

  static const _methods = MethodChannel('miau_treino/media_controls');
  static const _events = EventChannel('miau_treino/media_state');

  static Future<bool> openAppDetailsSettings() async {
    if (!const AndroidWorkoutMediaBridge().supported) return false;
    try {
      return await _methods.invokeMethod<bool>('openAppDetailsSettings') ??
          false;
    } on Exception {
      return false;
    }
  }

  @override
  bool get supported =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  @override
  Future<bool> hasAccess() async =>
      supported && (await _methods.invokeMethod<bool>('hasAccess') ?? false);

  @override
  Future<bool> openAccessSettings() async =>
      supported &&
      (await _methods.invokeMethod<bool>('openAccessSettings') ?? false);

  @override
  Stream<Object?> get states =>
      supported ? _events.receiveBroadcastStream() : const Stream.empty();

  @override
  Future<bool> command(String id, String action, {int? positionMs}) async =>
      supported &&
      (await _methods.invokeMethod<bool>('command', {
            'id': id,
            'action': action,
            if (positionMs != null) 'positionMs': positionMs,
          }) ??
          false);

  @override
  Future<bool> selectSession(String id) async =>
      supported &&
      (await _methods.invokeMethod<bool>('selectSession', {'id': id}) ?? false);
}

String _text(Object? value) => value is String ? value : '';

int? _nonNegativeInt(Object? value) =>
    value is num && value.isFinite && value >= 0 ? value.toInt() : null;

class WorkoutMediaSession {
  const WorkoutMediaSession({
    required this.id,
    required this.app,
    required this.appLabel,
    required this.title,
    required this.playing,
  });

  final String id, app, appLabel, title;
  final bool playing;

  String get source => appLabel.isNotEmpty ? appLabel : app;
}

class WorkoutMediaState {
  WorkoutMediaState._({
    required this.id,
    required this.playing,
    required this.title,
    required this.artist,
    required this.source,
    required this.artwork,
    required this.positionMs,
    required this.durationMs,
    required this.actions,
    required this.sessions,
  });

  static const _knownActions = {'pause', 'play', 'previous', 'next', 'seek'};

  static WorkoutMediaState? fromEvent(Object? event) {
    if (event is! Map || _text(event['id']).isEmpty) return null;
    final title = _text(event['title']);
    final app = _text(event['app']);
    final appLabel = _text(event['appLabel']);
    final artwork = event['artwork'];
    final entries = event['sessions'];
    final seen = <String>{};
    final sessions = <WorkoutMediaSession>[];
    if (entries is List) {
      for (final entry in entries) {
        if (entry is! Map) continue;
        final id = _text(entry['id']);
        if (id.isEmpty || !seen.add(id)) continue;
        sessions.add(
          WorkoutMediaSession(
            id: id,
            app: _text(entry['app']),
            appLabel: _text(entry['appLabel']),
            title: _text(entry['title']),
            playing: entry['playing'] == true,
          ),
        );
      }
    }
    final actions = event['actions'];
    return WorkoutMediaState._(
      id: event['id'] as String,
      playing: event['playing'] == true,
      title: title.isNotEmpty ? title : 'Música em reprodução',
      artist: _text(event['artist']),
      source: appLabel.isNotEmpty ? appLabel : app,
      artwork:
          artwork is Uint8List &&
              artwork.isNotEmpty &&
              artwork.lengthInBytes <= 1024 * 1024
          ? artwork
          : null,
      positionMs: _nonNegativeInt(event['positionMs']),
      durationMs: _nonNegativeInt(event['durationMs']),
      actions: Set.unmodifiable(
        actions is List
            ? actions.whereType<String>().where(_knownActions.contains)
            : const <String>[],
      ),
      sessions: List.unmodifiable(sessions),
    );
  }

  final String id, title, artist, source;
  final bool playing;
  final Uint8List? artwork;
  final int? positionMs, durationMs;
  final Set<String> actions;
  final List<WorkoutMediaSession> sessions;
  final _clock = Stopwatch()..start();

  int? get estimatedPositionMs {
    final position = positionMs;
    final duration = durationMs;
    if (position == null) return null;
    final estimate = position + (playing ? _clock.elapsedMilliseconds : 0);
    return duration == null ? estimate : estimate.clamp(0, duration);
  }
}

/// Share one controller between Settings and the session route. Call
/// setRouteActive(false) when covered/exited; application pause is observed
/// independently. The subscription remains active when a session is paused
/// (and therefore not visible) so a callback can automatically show it again.
class WorkoutMediaController extends ChangeNotifier
    with WidgetsBindingObserver {
  WorkoutMediaController({
    WorkoutMediaBridge? bridge,
    SharedPreferences? preferences,
  }) : _bridge = bridge ?? const AndroidWorkoutMediaBridge(),
       _preferences = preferences;

  final WorkoutMediaBridge _bridge;
  SharedPreferences? _preferences;
  Future<void>? _initializing;
  StreamSubscription<Object?>? _subscription;
  bool _enabled = false;
  bool _hasAccess = false;
  bool _routeActive = false;
  bool _foreground = true;
  bool _observing = false;
  bool _disposed = false;
  int _accessGeneration = 0;
  int _subscriptionGeneration = 0;
  WorkoutMediaState? _state;

  bool get supported => _bridge.supported;
  bool get enabled => _enabled;
  bool get hasAccess => _hasAccess;
  WorkoutMediaState? get state => _state;
  bool get visible => _canObserve && (_state?.playing ?? false);
  bool get _canObserve =>
      supported && _enabled && _hasAccess && _foreground && _routeActive;

  Future<void> initialize() => _initializing ??= _initialize();

  Future<void> _initialize() async {
    if (!supported || _disposed) return;
    final binding = WidgetsBinding.instance;
    _foreground =
        binding.lifecycleState == null ||
        binding.lifecycleState == AppLifecycleState.resumed;
    binding.addObserver(this);
    _observing = true;
    _preferences ??= await SharedPreferences.getInstance();
    if (_disposed) return;
    _enabled = _preferences!.getBool(workoutMediaPreferenceKey) ?? false;
    notifyListeners();
    await refreshAccess();
  }

  Future<void> setEnabled(bool value) async {
    await initialize();
    if (!supported || _disposed || value == _enabled) return;
    _enabled = value;
    if (!value) _reconcile();
    notifyListeners();
    await _preferences!.setBool(workoutMediaPreferenceKey, value);
    if (value) await refreshAccess();
  }

  Future<void> refreshAccess() async {
    if (!supported || _disposed || !_foreground) return;
    final generation = ++_accessGeneration;
    var access = false;
    try {
      access = await _bridge.hasAccess();
    } on Exception {
      // Permission is unavailable; do not show stale metadata.
    }
    if (_disposed || generation != _accessGeneration) return;
    _hasAccess = access;
    _reconcile();
    notifyListeners();
  }

  Future<bool> openAccessSettings() async {
    if (!supported || _disposed) return false;
    try {
      return await _bridge.openAccessSettings();
    } on Exception {
      return false;
    }
  }

  void setRouteActive(bool value) {
    if (_disposed || _routeActive == value) return;
    _routeActive = value;
    if (value) {
      if (_initializing == null) {
        unawaited(initialize());
      } else {
        unawaited(refreshAccess());
      }
    } else {
      _reconcile();
      notifyListeners();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _foreground = state == AppLifecycleState.resumed;
    if (_foreground) {
      unawaited(refreshAccess());
    } else {
      _accessGeneration++;
      _reconcile();
      notifyListeners();
    }
  }

  void _reconcile() {
    if (_disposed) return;
    if (!_canObserve) {
      _stop();
      return;
    }
    if (_subscription != null) return;
    final generation = ++_subscriptionGeneration;
    try {
      _subscription = _bridge.states.listen(
        (event) {
          if (generation != _subscriptionGeneration ||
              !_canObserve ||
              _disposed) {
            return;
          }
          if (event is Map && event['hasAccess'] == false) {
            _hasAccess = false;
            _stop();
          } else {
            final state = WorkoutMediaState.fromEvent(event);
            _state = state?.playing == true ? state : null;
          }
          notifyListeners();
        },
        onError: (Object _) {
          if (_disposed || generation != _subscriptionGeneration) return;
          _state = null;
          notifyListeners();
          unawaited(refreshAccess());
        },
        onDone: () {
          if (_disposed || generation != _subscriptionGeneration) return;
          _subscription = null;
          _state = null;
          notifyListeners();
        },
      );
    } on Exception {
      _stop();
    }
  }

  void _stop() {
    _subscriptionGeneration++;
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) unawaited(subscription.cancel());
    _state = null;
  }

  Future<bool> command(String action, {int? positionMs}) async {
    final current = _state;
    if (!visible || current == null || !current.actions.contains(action)) {
      return false;
    }
    if (action == 'seek' &&
        (positionMs == null ||
            positionMs < 0 ||
            positionMs > (current.durationMs ?? 0))) {
      return false;
    }
    try {
      return await _bridge.command(
        current.id,
        action,
        positionMs: action == 'seek' ? positionMs : null,
      );
    } on Exception {
      return false;
    }
  }

  Future<bool> selectSession(String id) async {
    if (!visible || !(_state?.sessions.any((item) => item.id == id) ?? false)) {
      return false;
    }
    try {
      return await _bridge.selectSession(id);
    } on Exception {
      return false;
    }
  }

  @override
  void dispose() {
    _disposed = true;
    _accessGeneration++;
    _stop();
    if (_observing) WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }
}

/// A self-collapsing widget: no music or access means exactly zero height.
/// Compact mode keeps the same controls but reduces decorative spacing.
class WorkoutMediaPlayer extends StatelessWidget {
  const WorkoutMediaPlayer({
    super.key,
    required this.controller,
    this.compact = false,
  });

  final WorkoutMediaController controller;
  final bool compact;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: controller,
    builder: (context, _) {
      final state = controller.state;
      if (!controller.visible || state == null) return const SizedBox.shrink();
      final theme = Theme.of(context);
      final colors = theme.colorScheme;
      final artwork = state.artwork;
      final side = compact ? 32.0 : 42.0;
      final fallback = ColoredBox(
        color: colors.secondaryContainer,
        child: Icon(
          Icons.pets_rounded,
          color: colors.onSecondaryContainer,
          size: 21,
        ),
      );
      final details = [
        state.artist,
        state.source,
      ].where((item) => item.isNotEmpty).join(' · ');
      return Card(
        margin: EdgeInsets.zero,
        color: colors.surfaceContainerHigh,
        child: Padding(
          padding: EdgeInsets.fromLTRB(compact ? 6 : 10, 2, 4, 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              LayoutBuilder(
                builder: (context, constraints) {
                  final music = <Widget>[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: SizedBox.square(
                        dimension: side,
                        child: artwork == null
                            ? fallback
                            : Image.memory(
                                artwork,
                                fit: BoxFit.cover,
                                cacheWidth: 96,
                                cacheHeight: 96,
                                excludeFromSemantics: true,
                                errorBuilder: (_, _, _) => fallback,
                              ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            state.title,
                            style: theme.textTheme.titleSmall,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          if (details.isNotEmpty)
                            Text(
                              details,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: colors.onSurfaceVariant,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                        ],
                      ),
                    ),
                  ];
                  final controls = [
                    if (state.actions.contains('previous'))
                      _button(
                        'Faixa anterior',
                        Icons.skip_previous_rounded,
                        'previous',
                      ),
                    if (state.actions.contains('pause'))
                      _button('Pausar música', Icons.pause_rounded, 'pause'),
                    if (state.actions.contains('next'))
                      _button('Próxima faixa', Icons.skip_next_rounded, 'next'),
                    if (state.sessions.length > 1)
                      PopupMenuButton<String>(
                        tooltip: 'Escolher reprodutor',
                        icon: const Icon(Icons.queue_music_rounded, size: 20),
                        initialValue: state.id,
                        onSelected: controller.selectSession,
                        itemBuilder: (context) => [
                          for (final session in state.sessions)
                            PopupMenuItem(
                              value: session.id,
                              child: Text(
                                session.title.isEmpty
                                    ? session.source
                                    : '${session.source} · ${session.title}',
                              ),
                            ),
                        ],
                      ),
                  ];
                  if (controls.isEmpty ||
                      constraints.maxWidth >=
                          controls.length * 48 + side + 60) {
                    return Row(children: [...music, ...controls]);
                  }
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Row(children: music),
                      Wrap(alignment: WrapAlignment.center, children: controls),
                    ],
                  );
                },
              ),
              if ((state.durationMs ?? 0) > 0 && state.positionMs != null)
                _MediaTimeline(
                  key: ValueKey(state.id),
                  state: state,
                  seek: state.actions.contains('seek')
                      ? (value) => controller.command('seek', positionMs: value)
                      : null,
                ),
            ],
          ),
        ),
      );
    },
  );

  Widget _button(String tooltip, IconData icon, String action) => IconButton(
    tooltip: tooltip,
    icon: Icon(icon, size: 20),
    onPressed: () => controller.command(action),
  );
}

class _MediaTimeline extends StatefulWidget {
  const _MediaTimeline({super.key, required this.state, this.seek});
  final WorkoutMediaState state;
  final Future<bool> Function(int)? seek;

  @override
  State<_MediaTimeline> createState() => _MediaTimelineState();
}

class _MediaTimelineState extends State<_MediaTimeline> {
  Timer? _time;
  double? _dragged;

  @override
  void initState() {
    super.initState();
    // Extrapolate the displayed position locally; never poll Android.
    _time = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_dragged == null && mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _time?.cancel();
    super.dispose();
  }

  String _minutes(int position) {
    final seconds = position ~/ 1000;
    return '${seconds ~/ 60}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final duration = widget.state.durationMs!;
    final position = _dragged?.round() ?? widget.state.estimatedPositionMs!;
    final clamped = position.clamp(0, duration);
    final percent = clamped / duration;
    return Row(
      children: [
        Text(_minutes(clamped), style: Theme.of(context).textTheme.labelSmall),
        Expanded(
          child: widget.seek == null
              ? Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: LinearProgressIndicator(
                    value: percent,
                    semanticsLabel: 'Progresso da música',
                    semanticsValue:
                        '${_minutes(clamped)} de ${_minutes(duration)}',
                  ),
                )
              : Slider(
                  value: percent,
                  onChanged: (value) =>
                      setState(() => _dragged = value * duration),
                  onChangeEnd: (value) {
                    setState(() => _dragged = null);
                    unawaited(widget.seek!((value * duration).round()));
                  },
                  semanticFormatterCallback: (value) =>
                      'Posição: ${_minutes((value * duration).round())}',
                ),
        ),
        Text(_minutes(duration), style: Theme.of(context).textTheme.labelSmall),
      ],
    );
  }
}
