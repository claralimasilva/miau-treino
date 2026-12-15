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

const homeWidgetChannel = MethodChannel('com.clara.miautreino/home_widget');

class TrainingStore extends ChangeNotifier {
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

  ActiveSession? _activeSession;

  /// A workout that was in progress when the app last stopped, if any.
  ActiveSession? get activeSession => _activeSession;

  Future<void> saveActiveSession(ActiveSession session) async {
    _activeSession = session;
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(activeSessionKey, session.encode());
  }

  Future<void> clearActiveSession() async {
    _activeSession = null;
    final preferences = await SharedPreferences.getInstance();
    await preferences.remove(activeSessionKey);
  }

  /// True when the last [load] skipped unreadable data (a copy was kept under
  /// [recoveryKey]). The UI tells the user once.
  bool get loadSkippedData => _loadSkippedData;
  bool _loadSkippedData = false;

  GenderPreference? _gender;
  GenderPreference get gender => _gender ?? GenderPreference.undefined;
  bool get shouldAskForGender => _gender == null;

  Future<void> saveGender(GenderPreference gender) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_genderKey, gender.name);
    _gender = gender;
    notifyListeners();
  }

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
      if (saved) await homeWidgetChannel.invokeMethod<void>('refresh');
    } on PlatformException {
      // Widget updates are independent of saving training data.
    } on MissingPluginException {
      // The home screen widget is Android-only.
    }
  }

  Future<void> load() async {
    final preferences = await SharedPreferences.getInstance();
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
      await clearActiveSession();
    }
    notifyListeners();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  }

  Future<void> _keepRecoveryCopy(
    SharedPreferences preferences,
    String saved,
  ) async {
    _loadSkippedData = true;
    // Keep the first unreadable copy: a later save has already lost data.
    if (preferences.getString(recoveryKey) != null) return;
    await preferences.setString(recoveryKey, saved);
  }

  Future<void> reset() async {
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
    notifyListeners();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  }

  Future<void> _save() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_storageKey, _data.encode());
    notifyListeners();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  }

  Future<void> saveUserName(String value) async {
    final preferences = await SharedPreferences.getInstance();
    _userName = value.trim().isEmpty ? null : value.trim();
    _namePrompted = true;
    await preferences.setString(_userNameKey, _userName ?? '');
    await preferences.setBool(_namePromptedKey, true);
    notifyListeners();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  }

  Future<void> saveWorkout(Workout updated) async {
    final workouts = [..._data.workouts];
    final index = workouts.indexWhere((workout) => workout.id == updated.id);
    if (index == -1) {
      workouts.add(updated);
    } else {
      workouts[index] = updated;
    }
    _data = TrainingData(
      workouts: workouts,
      history: _data.history,
      paymentDue: _data.paymentDue,
      monthlyAmount: _data.monthlyAmount,
    );
    await _save();
  }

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

  Future<void> deleteWorkout(String id) async {
    final workouts = _data.workouts
        .where((workout) => workout.id != id)
        .toList();
    if (workouts.length == _data.workouts.length) return;
    _data = TrainingData(
      workouts: workouts,
      history: _data.history,
      paymentDue: _data.paymentDue,
      monthlyAmount: _data.monthlyAmount,
    );
    await _save();
  }

  /// Deletes this exact record (by identity), so a history that changed while
  /// a confirmation was open never loses a different record.
  Future<void> deleteRecord(WorkoutRecord record) async {
    final index = _data.history.indexWhere((item) => identical(item, record));
    if (index == -1) return;
    final history = [..._data.history]..removeAt(index);
    await _saveHistory(history);
  }

  Future<void> savePayment({
    required DateTime dueDate,
    required double amount,
  }) async {
    _data = TrainingData(
      workouts: _data.workouts,
      history: _data.history,
      paymentDue: dueDate,
      monthlyAmount: amount,
    );
    await _save();
  }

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
  }) async {
    if (workoutActive) {
      throw StateError('Finalize o treino antes de restaurar.');
    }
    final preferences = await SharedPreferences.getInstance();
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
    Future<void> write(String key, Object? value) async {
      final saved = switch (value) {
        String text => await preferences.setString(key, text),
        bool flag => await preferences.setBool(key, flag),
        _ => await preferences.remove(key),
      };
      if (!saved) throw StateError('Falha ao salvar dados do backup.');
    }

    final attempted = <String>[];
    try {
      for (final entry in values.entries) {
        attempted.add(entry.key);
        await write(entry.key, entry.value);
      }
      if (reminder != null) await AppSettings().applyRestoredReminder(reminder);
    } catch (_) {
      if (previousReminder != null) {
        try {
          await AppSettings().applyRestoredReminder(previousReminder);
        } catch (_) {
          // Still restore the preferences below.
        }
      }
      for (final key in attempted.reversed) {
        try {
          await write(key, original[key]);
        } catch (_) {
          // Attempt to restore the other keys even if one write fails.
        }
      }
      rethrow;
    }
    _data = data;
    _userName = userName;
    _namePrompted = namePrompted;
    _gender = gender;
    notifyListeners();
    if (isAndroidPlatform) unawaited(_refreshHomeWidget());
  }

  Future<void> rateRecord(WorkoutRecord record, WorkoutRating rating) async {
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
  }

  Future<void> addRecord(WorkoutRecord record) =>
      _saveHistory([record, ..._data.history]);

  Future<void> _saveHistory(List<WorkoutRecord> history) async {
    _data = TrainingData(
      workouts: _data.workouts,
      history: history,
      paymentDue: _data.paymentDue,
      monthlyAmount: _data.monthlyAmount,
    );
    await _save();
  }
}
