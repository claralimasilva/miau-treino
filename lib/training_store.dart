import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models.dart';

class TrainingStore extends ChangeNotifier {
  static const _storageKey = 'miau_treino_data_v1';

  TrainingData _data = TrainingData(
    workouts: starterWorkouts(),
    history: const [],
  );
  TrainingData get data => _data;

  Future<void> load() async {
    final preferences = await SharedPreferences.getInstance();
    final saved = preferences.getString(_storageKey);
    if (saved != null) {
      try {
        _data = TrainingData.decode(saved);
      } on FormatException {
        // An invalid local save should not prevent the app from opening.
      } on TypeError {
        // Older or incomplete records fall back to the starter plan.
      }
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_storageKey, _data.encode());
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
      history: history.take(100).toList(),
      paymentDue: _data.paymentDue,
      monthlyAmount: _data.monthlyAmount,
    );
    await _save();
  }
}
