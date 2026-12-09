import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class TrainingStore extends ChangeNotifier {
  static const _storageKey = 'miau_treino_data_v1';
  static const _userNameKey = 'miau_treino_user_name_v1';
  static const _namePromptedKey = 'miau_treino_name_prompted_v1';

  String? _userName;
  bool _namePrompted = false;
  String? get userName => _userName;
  bool get shouldAskForName => !_namePrompted;

  TrainingData _data = TrainingData(
    workouts: starterWorkouts(),
    history: const [],
  );
  TrainingData get data => _data;

  Future<void> load() async {
    final preferences = await SharedPreferences.getInstance();
    _userName = preferences.getString(_userNameKey)?.trim();
    if (_userName?.isEmpty ?? false) _userName = null;
    _namePrompted = preferences.getBool(_namePromptedKey) ?? false;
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
    _data = TrainingData(workouts: starterWorkouts(), history: const []);
    notifyListeners();
  }

  Future<void> _save() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_storageKey, _data.encode());
    notifyListeners();
  }

  Future<void> saveUserName(String value) async {
    final preferences = await SharedPreferences.getInstance();
    _userName = value.trim().isEmpty ? null : value.trim();
    _namePrompted = true;
    await preferences.setString(_userNameKey, _userName ?? '');
    await preferences.setBool(_namePromptedKey, true);
    notifyListeners();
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
    _data = TrainingData(
      workouts: _data.workouts,
      history: history,
      paymentDue: _data.paymentDue,
      monthlyAmount: _data.monthlyAmount,
    );
    await _save();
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

  Future<void> addRecord(WorkoutRecord record) async {
    final history = [record, ..._data.history];
    _data = TrainingData(
      workouts: _data.workouts,
      history: history,
      paymentDue: _data.paymentDue,
      monthlyAmount: _data.monthlyAmount,
    );
    await _save();
  }
}
