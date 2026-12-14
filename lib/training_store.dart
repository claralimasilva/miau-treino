import 'dart:async';
import 'package:flutter/foundation.dart' show kIsWeb, defaultTargetPlatform, TargetPlatform;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_settings.dart';
import 'models.dart';
import 'workout_rating.dart';

const homeWidgetChannel = MethodChannel('com.clara.miautreino/home_widget');

class TrainingStore extends ChangeNotifier {
  static const _storageKey = 'miau_treino_data_v1';
  static const _userNameKey = 'miau_treino_user_name_v1';
  static const _namePromptedKey = 'miau_treino_name_prompted_v1';

  static const _genderKey = 'miau_treino_gender';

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

  Future<void> _refreshHomeWidget() async {
    try {
      await homeWidgetChannel.invokeMethod<void>('refresh');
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
    if (saved != null) {
      try {
        final restored = TrainingData.decode(saved);
        _data = restored;
      } on FormatException {
        // An invalid local save should not prevent the app from opening.
      } on TypeError {
        // Older or incomplete records fall back to the starter plan.
      }
    }
    notifyListeners();
    if ((!kIsWeb && defaultTargetPlatform == TargetPlatform.android)) unawaited(_refreshHomeWidget());
  }

  Future<void> reset() async {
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
    _data = TrainingData(workouts: starterWorkouts(), history: const []);
    notifyListeners();
    if ((!kIsWeb && defaultTargetPlatform == TargetPlatform.android)) unawaited(_refreshHomeWidget());
  }

  Future<void> _save() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_storageKey, _data.encode());
    notifyListeners();
    if ((!kIsWeb && defaultTargetPlatform == TargetPlatform.android)) unawaited(_refreshHomeWidget());
  }

  Future<void> saveUserName(String value) async {
    final preferences = await SharedPreferences.getInstance();
    _userName = value.trim().isEmpty ? null : value.trim();
    _namePrompted = true;
    await preferences.setString(_userNameKey, _userName ?? '');
    await preferences.setBool(_namePromptedKey, true);
    notifyListeners();
    if ((!kIsWeb && defaultTargetPlatform == TargetPlatform.android)) unawaited(_refreshHomeWidget());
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

  Future<void> deleteRecordAt(int index) async {
    if (index < 0 || index >= _data.history.length) return;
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
    return {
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
  }) async {
    final preferences = await SharedPreferences.getInstance();
    final values = <String, Object?>{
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
    } catch (_) {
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
    if ((!kIsWeb && defaultTargetPlatform == TargetPlatform.android)) unawaited(_refreshHomeWidget());
  }

  Future<void> rateRecord(WorkoutRecord record, WorkoutRating rating) async {
    final index = _data.history.indexOf(record);
    if (index == -1) return;
    final history = [..._data.history];
    history[index] = WorkoutRecord(
      name: record.name,
      workoutId: record.workoutId,
      date: record.date,
      minutes: record.minutes,
      muscleGroups: record.muscleGroups,
      performedExercises: record.performedExercises,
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
