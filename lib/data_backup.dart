import 'dart:convert';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'app_settings.dart';
import 'browser_download.dart';
import 'cloud_auto.dart';
import 'models.dart';
import 'platform_support.dart';
import 'training_store.dart';
import 'workout_rating.dart';

const _backupChannel = MethodChannel('com.clara.miautreino/backup');
const _backupFormat = 'miau-treino-backup';
const maxBrowserBackupBytes = 32 * 1024 * 1024;

Future<String?> selectBrowserBackup() async {
  final file = await openFile(
    acceptedTypeGroups: const [
      XTypeGroup(
        label: 'Backup JSON',
        extensions: ['json'],
        mimeTypes: ['application/json'],
      ),
    ],
  );
  if (file == null) return null;
  if (await file.length() > maxBrowserBackupBytes) {
    throw const FormatException('Arquivo de backup muito grande.');
  }
  return utf8.decode(await file.readAsBytes());
}

class TrainingBackup {
  const TrainingBackup({
    required this.data,
    required this.userName,
    required this.namePrompted,
    required this.notificationsEnabled,
    required this.automaticUpdatesEnabled,
    this.gender,
    this.reminder,
  });

  final TrainingData data;
  final String? userName;
  final bool namePrompted;
  final bool? notificationsEnabled;
  final bool automaticUpdatesEnabled;
  final GenderPreference? gender;
  final TrainingReminder? reminder;

  static Future<String> encode(TrainingStore store) async {
    await store.waitForWrites();
    return jsonEncode({
      'format': _backupFormat,
      'version': 1,
      'data': jsonDecode(store.data.encode()),
      ...await store.backupPreferences(),
    });
  }

  factory TrainingBackup.decode(String source) {
    final document = jsonDecode(source);
    if (document is! Map<String, dynamic> ||
        document['format'] != _backupFormat ||
        document['version'] != 1) {
      throw const FormatException('Formato de backup incompatível.');
    }

    final data = document['data'];
    final name = document['userName'];
    final prompted = document['namePrompted'];
    final notifications = document['notificationsEnabled'];
    final updates = document['automaticUpdatesEnabled'];
    final rawReminder = document['workoutReminder'];
    final reminder = rawReminder == null
        ? null
        : TrainingReminder.fromJson(rawReminder);
    if (data is! Map<String, dynamic> ||
        (name != null && name is! String) ||
        prompted is! bool ||
        (notifications != null && notifications is! bool) ||
        updates is! bool ||
        !_validTrainingData(data)) {
      throw const FormatException('Dados do backup inválidos.');
    }

    return TrainingBackup(
      data: TrainingData.decode(jsonEncode(data)),
      userName: name as String?,
      namePrompted: prompted,
      notificationsEnabled: notifications as bool?,
      automaticUpdatesEnabled: updates,
      gender: GenderPreference.values.asNameMap()[document['gender']],
      reminder: reminder,
    );
  }

  static bool _validTrainingData(Map<String, dynamic> data) {
    final workouts = data['workouts'];
    final history = data['history'];
    final due = data['paymentDue'];
    final amount = data['monthlyAmount'];
    final paymentDay = data['paymentDay'];
    if (data['version'] != 1 ||
        workouts is! List ||
        history is! List ||
        (due != null && !_isDate(due)) ||
        (paymentDay != null &&
            (paymentDay is! int || paymentDay < 1 || paymentDay > 31)) ||
        amount is! num ||
        !amount.isFinite) {
      return false;
    }

    final ids = <String>{};
    final sessions = <String>{};
    return workouts.every((workout) {
          if (workout is! Map<String, dynamic> ||
              workout['id'] is! String ||
              (workout['id'] as String).trim().isEmpty ||
              !ids.add(workout['id'] as String) ||
              workout['name'] is! String) {
            return false;
          }
          final exercises = workout['exercises'];
          final exerciseIds = <String>{};
          return exercises is List &&
              exercises.every(
                (exercise) =>
                    _validExercise(exercise) &&
                    exerciseIds.add((exercise as Map)['id'] as String),
              );
        }) &&
        history.every((record) {
          if (!_validRecord(record)) return false;
          final row = record as Map;
          final id = row['id'];
          return id == null || sessions.add(id as String);
        });
  }

  // Every field the app reads later is checked here: a value of the wrong
  // type would otherwise be restored and only fail later (in reports or
  // when saving the next workout).
  static bool _validRecord(Object? record) {
    if (record is! Map<String, dynamic>) return false;
    final minutes = record['minutes'];
    final rating = record['rating'];
    final workoutId = record['workoutId'];
    final id = record['id'];
    final completed = record['completedWorkout'];
    return record['name'] is String &&
        _isDate(record['date']) &&
        minutes is int &&
        minutes >= 0 &&
        _isOptionalTextList(record['muscleGroups']) &&
        _isOptionalTextList(record['performedExercises']) &&
        (record['performedSets'] == null ||
            PerformedSet.validList(record['performedSets'])) &&
        (record['weeklyPlan'] == null ||
            WeeklyPlanSnapshot.valid(record['weeklyPlan'])) &&
        (rating == null ||
            WorkoutRating.values.asNameMap().containsKey(rating)) &&
        (workoutId == null || workoutId is String) &&
        (id == null || id is String && id.trim().isNotEmpty) &&
        (completed == null || completed is bool);
  }

  static bool _isOptionalTextList(Object? value) =>
      value == null || value is List && value.every((item) => item is String);

  static bool _validExercise(Object? exercise) {
    if (exercise is! Map<String, dynamic>) return false;
    final weight = exercise['weight'];
    final duration = exercise['durationSeconds'];
    final timedSets = exercise['timedSets'];
    final speed = exercise['speedKmh'];
    return exercise['id'] is String &&
        (exercise['id'] as String).trim().isNotEmpty &&
        exercise['name'] is String &&
        exercise['focus'] is String &&
        _isPositiveInt(exercise['sets']) &&
        _isPositiveInt(exercise['reps']) &&
        weight is num &&
        weight.isFinite &&
        (duration == null || _isPositiveInt(duration)) &&
        (timedSets == null ||
            timedSets is int && timedSets >= 1 && timedSets <= 20) &&
        (speed == null || speed is num && speed.isFinite && speed >= 0) &&
        exercise['restSeconds'] is int &&
        (exercise['restSeconds'] as int) >= 0;
  }

  static bool _isPositiveInt(Object? value) => value is int && value > 0;

  static bool _isDate(Object? value) =>
      value is String && DateTime.tryParse(value) != null;

  Future<void> restore(TrainingStore store) => store.restoreBackup(
    data: data,
    userName: userName,
    namePrompted: namePrompted,
    notificationsEnabled: notificationsEnabled,
    automaticUpdatesEnabled: automaticUpdatesEnabled,
    gender: gender,
    reminder: reminder,
  );
}

class DataBackupCard extends StatefulWidget {
  const DataBackupCard({
    super.key,
    required this.store,
    required this.onRestored,
  });

  final TrainingStore store;
  final Future<void> Function() onRestored;

  @override
  State<DataBackupCard> createState() => _DataBackupCardState();
}

class _DataBackupCardState extends State<DataBackupCard> {
  bool _busy = false;

  Future<void> _export() async {
    final content = await TrainingBackup.encode(widget.store);
    if (kIsWeb) {
      final bytes = utf8.encode(content);
      if (bytes.length > maxBrowserBackupBytes) {
        _message('O backup excede o limite de 32 MB do navegador.');
        return;
      }
      downloadBrowserFile(bytes, 'miau-treino-backup.json', 'application/json');
      _message('Download do backup solicitado.');
      return;
    }
    final saved = await _backupChannel.invokeMethod<bool>(
      'export',
      <String, Object>{'content': content},
    );
    if (saved == true) _message('Backup exportado.');
  }

  Future<void> _import() async {
    final content = kIsWeb
        ? await selectBrowserBackup()
        : await _backupChannel.invokeMethod<String>('import');
    if (content == null || !mounted) return;
    final backup = TrainingBackup.decode(content);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Restaurar backup?'),
        content: const Text(
          'As fichas, o histórico e as preferências neste aparelho serão substituídos pelos dados do backup.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Restaurar'),
          ),
        ],
      ),
    );

    if (confirmed != true || !mounted) return;
    if (widget.store.workoutActive ||
        widget.store.cloudApplying ||
        trainingCloudBusy) {
      _message('Finalize o treino ou a sincronização antes de restaurar.');
      return;
    }
    trainingCloudBusy = true;
    widget.store.cloudApplying = true;
    try {
      await backup.restore(widget.store);
      if (!mounted) return;
      await widget.onRestored();
      _message('Backup restaurado.');
    } finally {
      widget.store.cloudApplying = false;
      trainingCloudBusy = false;
    }
  }

  Future<void> _run(Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
    } on FormatException {
      _message('Arquivo de backup inválido, incompatível ou muito grande.');
    } catch (_) {
      _message('Não foi possível concluir a operação de backup.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _message(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    if (!isAndroidPlatform && !kIsWeb) return const SizedBox.shrink();
    return Card(
      child: Column(
        children: [
          ListTile(
            leading: const Icon(Icons.file_upload_outlined),
            title: const Text('Exportar backup'),
            subtitle: const Text('Salve uma cópia dos seus dados.'),
            onTap: _busy ? null : () => _run(_export),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.file_download_outlined),
            title: const Text('Importar backup'),
            subtitle: const Text('Restaure dados de outro aparelho.'),
            onTap: _busy ? null : () => _run(_import),
          ),
          if (_busy) const LinearProgressIndicator(),
        ],
      ),
    );
  }
}
