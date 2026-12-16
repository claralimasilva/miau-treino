import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'active_session.dart';
import 'app_settings.dart';
import 'models.dart';
import 'platform_support.dart';
import 'workout_rating.dart';
import 'widget_snapshot.dart';

const homeWidgetChannel = MethodChannel('com.clara.miautreino/home_widget');

class TrainingStore extends ChangeNotifier {
  TrainingStore({
    Future<bool> Function(SharedPreferences, String, String)? writeString,
  }) : _writeString = writeString ?? _defaultWriteString;

  final Future<bool> Function(SharedPreferences, String, String) _writeString;
  static Future<bool> _defaultWriteString(
    SharedPreferences prefs,
    String key,
    String value,
  ) => prefs.setString(key, value);
  Future<void>? _tail;
  bool _restoreBlocked = false;

  // Serialise writes so delayed snapshots cannot resurrect finished sessions.
  // An idle queue has no pending Future tied to the zone that created the store.
  Future<void> _serial(Future<void> Function() action) {
    Future<void> run() {
      if (_restoreBlocked) {
        throw StateError('Reabra o app para recuperar a restauração anterior.');
      }
      return action();
    }

    final previous = _tail;
    final operation = previous == null
        ? Future<void>.sync(run)
        : previous.then((_) => run());
    late final Future<void> tail;
    void release() {
      if (identical(_tail, tail)) _tail = null;
    }

    tail = operation.then<void>(
      (_) => release(),
      onError: (Object _, StackTrace _) => release(),
    );
    _tail = tail;
    return operation;
  }

  Future<void> waitForWrites() => _tail ?? Future<void>.value();

  Future<void> _checkedString(
    SharedPreferences prefs,
    String key,
    String value,
  ) async {
    try {
      if (!await _writeString(prefs, key, value)) {
        throw StateError('Não foi possível salvar os dados.');
      }
    } catch (_) {
      await prefs.reload();
      rethrow;
    }
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  static const _storageKey = 'miau_treino_data_v1';
  static const _userNameKey = 'miau_treino_user_name_v1';
  static const _namePromptedKey = 'miau_treino_name_prompted_v1';

  static const _genderKey = 'miau_treino_gender';
  static const _widgetNextWorkoutKey = 'miau_treino_widget_next_workout_v1';

  /// Copy of a saved text that could not be read completely. Kept until the
  /// user erases all data, so nothing is lost if a later version (or manual
  /// recovery) can read it.
  static const recoveryKey = 'miau_treino_data_v1_recovery';

  static const activeSessionKey = 'miau_treino_active_session_v1';
  static const restoreJournalKey = 'miau_treino_restore_journal_v1';
  static const _restoreKeys = <String>{
    _storageKey,
    _userNameKey,
    _namePromptedKey,
    _genderKey,
    AppSettings.notificationsKey,
    AppSettings.automaticUpdatesKey,
    AppSettings.reminderBackupKey,
  };

  ActiveSession? _activeSession;

  /// A workout that was in progress when the app last stopped, if any.
  ActiveSession? get activeSession => _activeSession;

  Future<void> saveActiveSession(ActiveSession session) => _serial(() async {
    final preferences = await SharedPreferences.getInstance();
    await _checkedString(preferences, activeSessionKey, session.encode());
    _activeSession = session;
    if (isAndroidPlatform) await _refreshHomeWidget();
    _changed();
  });

  Future<void> clearActiveSession() => _serial(() async {
    final preferences = await SharedPreferences.getInstance();
    if (!await preferences.remove(activeSessionKey)) {
      await preferences.reload();
      throw StateError('Não foi possível encerrar a sessão local.');
    }
    _activeSession = null;
    if (isAndroidPlatform) await _refreshHomeWidget();
    _changed();
  });

  /// Reload only the session after the native widget has yielded ownership.
  Future<ActiveSession?> reloadWidgetSession() async {
    await waitForWrites();
    final preferences = await SharedPreferences.getInstance();
    await preferences.reload();
    final session = ActiveSession.tryDecode(
      preferences.getString(activeSessionKey),
    );
    _activeSession = session;
    _changed();
    return session;
  }

  void forgetSavedSession(String? id) {
    if (id != null && _data.history.any((record) => record.id == id)) {
      _activeSession = null;
    }
  }

  /// True when the last [load] skipped unreadable data (a copy was kept under
  /// [recoveryKey]). The UI tells the user once.
  bool get loadSkippedData => _loadSkippedData;
  bool _loadSkippedData = false;

  GenderPreference? _gender;
  GenderPreference get gender => _gender ?? GenderPreference.undefined;
  bool get shouldAskForGender => _gender == null;

  Future<void> saveGender(GenderPreference gender) => _serial(() async {
    final preferences = await SharedPreferences.getInstance();
    await _checkedString(preferences, _genderKey, gender.name);
    _gender = gender;
    _changed();
  });

  String? _userName;
  bool _namePrompted = false;
  String? get userName => _userName;
  bool get shouldAskForName => !_namePrompted;

  TrainingData _data = TrainingData(
    workouts: starterWorkouts(),
    history: const [],
  );
  TrainingData get data => _data;
  bool workoutRouteActive = false;
  VoidCallback? openActiveWidgetExercise;
  bool get workoutActive => workoutRouteActive || _activeSession != null;
  bool _cloudApplying = false;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  bool get cloudApplying => _cloudApplying;
  set cloudApplying(bool value) {
    if (_cloudApplying == value) return;
    _cloudApplying = value;
    if (!_disposed) notifyListeners();
  }

  Future<void> _refreshHomeWidget() async {
    try {
      final preferences = await SharedPreferences.getInstance();
      final saved = await preferences.setString(
        _widgetNextWorkoutKey,
        _data.nextWorkout?.name ?? '',
      );
      final next = _data.nextWorkout;
      final snapshotSaved = await preferences.setString(
        'miau_treino_widget_suggestion_v1',
        next == null ? '' : jsonEncode(workoutWidgetSnapshot(next)),
      );
      final catalogSaved = await preferences.setString(
        'miau_treino_widget_catalog_v1',
        jsonEncode([
          for (final workout in _data.workouts) workoutWidgetSnapshot(workout),
        ]),
      );
      if (saved && snapshotSaved && catalogSaved) {
        await homeWidgetChannel.invokeMethod<void>('refresh');
      }
    } on PlatformException {
      // Widget updates are independent of saving training data.
    } on MissingPluginException {
      // The home screen widget is Android-only.
    }
  }

  Future<void> load() async {
    final preferences = await SharedPreferences.getInstance();
    await _recoverRestore(preferences);
    _restoreBlocked = false;
    _userName = preferences.getString(_userNameKey)?.trim();
    if (_userName?.isEmpty ?? false) _userName = null;
    _namePrompted = preferences.getBool(_namePromptedKey) ?? false;
    _gender = GenderPreference.values
        .asNameMap()[preferences.getString(_genderKey)];
    final saved = preferences.getString(_storageKey);
    _loadSkippedData = false;
    if (saved != null) {
      try {
        final restored = TrainingData.decodeReport(saved);
        _data = restored.data;
        if (restored.skipped > 0) await _keepRecoveryCopy(preferences, saved);
      } on FormatException {
        // An unreadable save must not stop the app from opening, and must
        // not be lost when the starter plan is saved over it.
        await _keepRecoveryCopy(preferences, saved);
      }
    }
    _activeSession = ActiveSession.tryDecode(
      preferences.getString(activeSessionKey),
    );
    // The app may have stopped right after saving the record but before
    // clearing the session: never offer to resume a session already saved.
    if (_activeSession case final session?
        when _data.history.any(
          (record) => session.id != null && record.id != null
              ? record.id == session.id
              : record.date == session.started &&
                    (record.workoutId == null ||
                        record.workoutId == session.workout.id),
        )) {
      try {
        await clearActiveSession();
      } catch (_) {
        // The record is already durable; do not offer to resume it.
        _activeSession = null;
      }
    }
    _changed();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  }

  Future<void> _keepRecoveryCopy(
    SharedPreferences preferences,
    String saved,
  ) async {
    _loadSkippedData = true;
    // Keep the first unreadable copy: a later save has already lost data.
    if (preferences.getString(recoveryKey) != null) return;
    await _checkedString(preferences, recoveryKey, saved);
  }

  Future<void> reset() => _serial(() async {
    if (cloudApplying || workoutActive) {
      throw StateError('Treino ou sincronização em andamento.');
    }
    final preferences = await SharedPreferences.getInstance();
    try {
      if (!await preferences.clear()) {
        throw StateError('Não foi possível apagar os dados locais.');
      }
    } catch (_) {
      await preferences.reload();
      rethrow;
    }
    _userName = null;
    _namePrompted = false;
    _gender = null;
    _activeSession = null;
    _data = TrainingData(workouts: starterWorkouts(), history: const []);
    _changed();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  });

  Future<void> _commitData(TrainingData next) async {
    final preferences = await SharedPreferences.getInstance();
    await _checkedString(preferences, _storageKey, next.encode());
    _data = next;
    _changed();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  }

  Future<void> saveUserName(String value) => _serial(() async {
    final preferences = await SharedPreferences.getInstance();
    final name = value.trim().isEmpty ? null : value.trim();
    final previous = preferences.getString(_userNameKey);
    try {
      await _checkedString(preferences, _userNameKey, name ?? '');
      if (!await preferences.setBool(_namePromptedKey, true)) {
        throw StateError('Não foi possível salvar o perfil.');
      }
    } catch (_) {
      if (previous == null) {
        await preferences.remove(_userNameKey);
      } else {
        await preferences.setString(_userNameKey, previous);
      }
      await preferences.reload();
      rethrow;
    }
    _userName = name;
    _namePrompted = true;
    _changed();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  });

  Future<void> saveWorkout(Workout updated) => _serial(() async {
    final workouts = [..._data.workouts];
    final index = workouts.indexWhere((workout) => workout.id == updated.id);
    if (index == -1) {
      workouts.add(updated);
    } else {
      workouts[index] = updated;
    }
    await _commitData(
      TrainingData(
        workouts: workouts,
        history: _data.history,
        paymentDue: _data.paymentDue,
        paymentDay: _data.paymentDay,
        monthlyAmount: _data.monthlyAmount,
      ),
    );
  });

  Future<void> addWorkout(String name) async {
    final id = DateTime.now().microsecondsSinceEpoch.toString();
    await saveWorkout(
      Workout(
        id: id,
        name: name,
        exercises: [
          Exercise(
            id: '${id}a',
            name: 'Novo exercício',
            focus: 'Grupo muscular',
          ),
        ],
      ),
    );
  }

  Future<void> deleteWorkout(String id) => _serial(() async {
    final workouts = _data.workouts
        .where((workout) => workout.id != id)
        .toList();
    if (workouts.length == _data.workouts.length) return;
    await _commitData(
      TrainingData(
        workouts: workouts,
        history: _data.history,
        paymentDue: _data.paymentDue,
        paymentDay: _data.paymentDay,
        monthlyAmount: _data.monthlyAmount,
      ),
    );
  });

  /// Deletes this exact record (by identity), so a history that changed while
  /// a confirmation was open never loses a different record.
  Future<void> deleteRecord(WorkoutRecord record) => _serial(() async {
    final index = _data.history.indexWhere((item) => identical(item, record));
    if (index == -1) return;
    final history = [..._data.history]..removeAt(index);
    await _saveHistory(history);
  });

  Future<void> savePayment({
    required DateTime dueDate,
    required double amount,
  }) => _serial(() async {
    await _commitData(
      TrainingData(
        workouts: _data.workouts,
        history: _data.history,
        paymentDue: dueDate,
        paymentDay: dueDate == _data.paymentDue
            ? _data.paymentDay ?? dueDate.day
            : dueDate.day,
        monthlyAmount: amount,
      ),
    );
  });

  /// Advances exactly one billing cycle; a stale confirmation cannot pay twice.
  Future<void> markPaymentPaid(DateTime expectedDue) => _serial(() async {
    if (_data.paymentDue != expectedDue) {
      throw StateError('O vencimento mudou. Confira a mensalidade novamente.');
    }
    await _commitData(
      TrainingData(
        workouts: _data.workouts,
        history: _data.history,
        paymentDue: _data.nextPaymentDue,
        paymentDay: _data.paymentDay ?? expectedDue.day,
        monthlyAmount: _data.monthlyAmount,
      ),
    );
  });

  Future<Map<String, Object?>> backupPreferences() async {
    final preferences = await SharedPreferences.getInstance();
    final reminder = await AppSettings().backupReminder();
    return {
      if (reminder != null) 'workoutReminder': reminder.toJson(),
      'userName': _userName,
      'namePrompted': _namePrompted,
      'gender': _gender?.name,
      'notificationsEnabled': preferences.getBool(AppSettings.notificationsKey),
      'automaticUpdatesEnabled':
          preferences.getBool(AppSettings.automaticUpdatesKey) ?? true,
    };
  }

  Future<void> restoreBackup({
    required TrainingData data,
    required String? userName,
    required bool namePrompted,
    required bool? notificationsEnabled,
    required bool automaticUpdatesEnabled,
    GenderPreference? gender,
    TrainingReminder? reminder,
  }) => _serial(() async {
    if (workoutActive) {
      throw StateError('Finalize o treino antes de restaurar.');
    }
    final preferences = await SharedPreferences.getInstance();
    await _recoverRestore(preferences);
    final previousReminder = reminder == null
        ? null
        : await AppSettings().backupReminder();
    final values = <String, Object?>{
      if (reminder != null)
        AppSettings.reminderBackupKey: jsonEncode(reminder.toJson()),
      _storageKey: data.encode(),
      _userNameKey: userName,
      _namePromptedKey: namePrompted,
      _genderKey: gender?.name,
      AppSettings.notificationsKey: notificationsEnabled,
      AppSettings.automaticUpdatesKey: automaticUpdatesEnabled,
    };
    final original = {for (final key in values.keys) key: preferences.get(key)};
    await _checkedString(
      preferences,
      restoreJournalKey,
      jsonEncode({
        'original': original,
        'reminder': previousReminder?.toJson(),
      }),
    );
    Future<void> write(String key, Object? value) async {
      final saved = switch (value) {
        String text => await _writeString(preferences, key, text),
        bool flag => await preferences.setBool(key, flag),
        _ => await preferences.remove(key),
      };
      if (!saved) throw StateError('Falha ao salvar dados do backup.');
    }

    try {
      for (final entry in values.entries) {
        await write(entry.key, entry.value);
      }
      if (reminder != null) await AppSettings().applyRestoredReminder(reminder);
      if (!await preferences.remove(restoreJournalKey)) {
        throw StateError('Não foi possível confirmar a restauração.');
      }
    } catch (_) {
      // If rollback also fails, retain the journal for recovery on next launch.
      try {
        await preferences.reload();
        await _recoverRestore(preferences);
      } catch (_) {
        // Keep the original exception; the journal remains on disk.
        _restoreBlocked = true;
      }
      rethrow;
    }
    _data = data;
    _userName = userName;
    _namePrompted = namePrompted;
    _gender = gender;
    _changed();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  });

  Future<void> _recoverRestore(SharedPreferences preferences) async {
    final raw = preferences.getString(restoreJournalKey);
    if (raw == null) return;
    final journal = jsonDecode(raw);
    if (journal is! Map || journal['original'] is! Map) {
      throw const FormatException('Recuperação de backup inválida.');
    }
    final original = journal['original'] as Map;
    if (original.keys.any((key) => !_restoreKeys.contains(key)) ||
        original.values.any(
          (value) => value != null && value is! String && value is! bool,
        )) {
      throw const FormatException('Recuperação de backup inválida.');
    }
    for (final entry in original.entries) {
      final key = entry.key as String;
      final saved = switch (entry.value) {
        String text => await _writeString(preferences, key, text),
        bool flag => await preferences.setBool(key, flag),
        _ => await preferences.remove(key),
      };
      if (!saved) {
        throw StateError('Não foi possível recuperar o backup anterior.');
      }
    }
    final reminder = journal['reminder'];
    if (reminder != null) {
      final parsed = TrainingReminder.fromJson(reminder);
      await AppSettings().applyRestoredReminder(parsed);
    }
    if (!await preferences.remove(restoreJournalKey)) {
      throw StateError('Não foi possível concluir a recuperação.');
    }
  }

  Future<void> rateRecord(WorkoutRecord record, WorkoutRating rating) =>
      _serial(() async {
        final index = _data.history.indexOf(record);
        if (index == -1) return;
        final history = [..._data.history];
        history[index] = WorkoutRecord(
          name: record.name,
          id: record.id,
          workoutId: record.workoutId,
          date: record.date,
          minutes: record.minutes,
          muscleGroups: record.muscleGroups,
          performedExercises: record.performedExercises,
          performedSets: record.performedSets,
          weeklyPlan: record.weeklyPlan,
          completedWorkout: record.completedWorkout,
          rating: rating,
        );
        await _saveHistory(history);
      });

  Future<void> addRecord(WorkoutRecord record) => _serial(() async {
    if (record.id != null &&
        _data.history.any((item) => item.id == record.id)) {
      return;
    }
    await _saveHistory([record, ..._data.history]);
  });

  Future<void> _saveHistory(List<WorkoutRecord> history) async {
    await _commitData(
      TrainingData(
        workouts: _data.workouts,
        history: history,
        paymentDue: _data.paymentDue,
        paymentDay: _data.paymentDay,
        monthlyAmount: _data.monthlyAmount,
      ),
    );
  }
}
