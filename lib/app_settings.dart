import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:shared_preferences/shared_preferences.dart';

import 'platform_support.dart';
import 'web_push.dart';
import 'workout_attendance.dart';
import 'workout_attendance_web.dart';

class TrainingReminder {
  const TrainingReminder(this.minute, this.days);
  final int? minute;
  final List<int> days;

  Map<String, Object?> toJson() => {'minute': minute, 'days': days};

  factory TrainingReminder.fromJson(Object? json) {
    if (json is! Map) throw const FormatException('Lembrete inválido.');
    final minute = json['minute'];
    final days = json['days'];
    if (!json.containsKey('minute') ||
        (minute != null && (minute is! int || minute < 0 || minute > 1439)) ||
        days is! List ||
        days.isEmpty ||
        days.any((day) => day is! int || day < 1 || day > 7) ||
        days.toSet().length != days.length) {
      throw const FormatException('Horário ou dias do lembrete inválidos.');
    }
    return TrainingReminder(minute as int?, days.cast<int>().toList()..sort());
  }
}

class AppSettingsValues {
  const AppSettingsValues({
    required this.notificationsEnabled,
    required this.automaticUpdatesEnabled,
  });

  final bool notificationsEnabled;
  final bool automaticUpdatesEnabled;
}

class AppSettings {
  static const _channel = MethodChannel('com.clara.miautreino/app_settings');
  static const _notificationsKey = 'miau_notifications_enabled';
  static const _automaticUpdatesKey = 'miau_automatic_updates_enabled';

  static const notificationsKey = _notificationsKey;
  static const automaticUpdatesKey = _automaticUpdatesKey;
  static const reminderBackupKey = 'miau_treino_reminder_backup_v1';

  Future<String> webReminderStorageValue(TrainingReminder reminder) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(reminderBackupKey);
    final current = raw == null
        ? <String, dynamic>{}
        : jsonDecode(raw) as Map<String, dynamic>;
    final previous = current['minute'] as int?;
    final plans = WorkoutAttendance.fromJson(current).plans;
    final now = clock.now();
    final known = current.containsKey('plans') || previous == null
        ? plans
        : WorkoutAttendance.revise(
            plans: plans,
            now: now,
            previousMinute: null,
            minute: previous,
            days: TrainingReminder.fromJson(current).days,
          );
    return jsonEncode({
      ...reminder.toJson(),
      'plans': WorkoutAttendance.revise(
        plans: known,
        now: now,
        previousMinute: previous,
        minute: reminder.minute,
        days: reminder.days,
      ),
    });
  }

  Future<void> initializeWebAttendance() async {
    if (!kIsWeb) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload();
    final raw = prefs.getString(reminderBackupKey);
    if (raw == null) return;
    final current = jsonDecode(raw) as Map<String, dynamic>;
    if (current.containsKey('plans')) return;
    final reminder = TrainingReminder.fromJson(current);
    final value = jsonEncode({
      ...current,
      'plans': WorkoutAttendance.revise(
        plans: const {},
        now: clock.now(),
        previousMinute: null,
        minute: reminder.minute,
        days: reminder.days,
      ),
    });
    if (!await prefs.setString(reminderBackupKey, value)) {
      throw StateError('Não foi possível salvar o planejamento.');
    }
  }

  Future<WorkoutAttendance> workoutAttendance() async {
    if (kIsWeb) {
      await initializeWebAttendance();
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(reminderBackupKey);
      return WorkoutAttendance.fromJson({
        if (raw != null) ...jsonDecode(raw) as Map<String, dynamic>,
        'decisions': await webAttendanceDecisions(),
      });
    }
    if (!isAndroidPlatform) return const WorkoutAttendance();
    final raw = await _channel.invokeMethod<String>('workoutAttendance');
    return WorkoutAttendance.fromJson(jsonDecode(raw!) as Map<String, dynamic>);
  }

  Future<void> correctWorkoutAttendance(String day) async {
    if (kIsWeb) {
      await correctWebAttendance(day);
    } else {
      await _channel.invokeMethod<void>('correctWorkoutAttendance', {
        'day': day,
      });
    }
  }

  Future<TrainingReminder?> backupReminder() async {
    if (isAndroidPlatform) {
      final minute = await workoutReminderTime();
      final days = await workoutReminderDays();
      return TrainingReminder(minute, days.toList()..sort());
    }
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(reminderBackupKey);
    if (raw == null) return null;
    return TrainingReminder.fromJson(jsonDecode(raw));
  }

  Future<void> applyRestoredReminder(TrainingReminder reminder) async {
    if (kIsWeb) await stopWebPush();
    if (!isAndroidPlatform) return;
    // Restore the schedule without requesting OS permissions in the background.
    await _channel.invokeMethod<void>('configureWorkoutReminder', {
      'minuteOfDay': reminder.minute,
      'days': reminder.days,
    });
  }

  Future<AppSettingsValues> load() async {
    final preferences = await SharedPreferences.getInstance();
    return AppSettingsValues(
      notificationsEnabled: preferences.getBool(_notificationsKey) ?? false,
      automaticUpdatesEnabled:
          preferences.getBool(_automaticUpdatesKey) ?? true,
    );
  }

  Future<void> clearNativeAppData() async {
    if (kIsWeb) {
      await stopWebPush();
      await clearWebAttendance();
    }
    _resetGeneration++;
    _checkedAtStartup = false;
    try {
      await _channel.invokeMethod<void>('clearLocalAppData');
    } on MissingPluginException {
      // Other platforms have no native alarms or update downloads.
    }
  }

  Future<bool> shouldOfferNotifications() async {
    final preferences = await SharedPreferences.getInstance();
    if (preferences.containsKey(_notificationsKey)) return false;
    try {
      return await _channel.invokeMethod<bool>(
            'supportsWorkoutNotifications',
          ) ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<bool> setNotificationsEnabled(bool enabled) async {
    final preferences = await SharedPreferences.getInstance();
    if (kIsWeb) {
      if (!await preferences.setBool(_notificationsKey, enabled)) {
        throw StateError('Não foi possível salvar a preferência de som.');
      }
      return enabled;
    }
    if (enabled) {
      final accepted =
          await _channel.invokeMethod<bool>('requestNotificationsPermission') ??
          false;
      await preferences.setBool(_notificationsKey, accepted);
      return accepted;
    }
    await preferences.setBool(_notificationsKey, false);
    return false;
  }

  Future<void> requestNotificationPermissionAtStartup() async {
    if (kIsWeb) return;
    try {
      final canRequest =
          await _channel.invokeMethod<bool>('canRequestWorkoutNotifications') ??
          false;
      if (canRequest) await setNotificationsEnabled(true);
    } catch (_) {
      // Android permission setup cannot prevent the app from opening.
    }
  }

  Future<void> openAndroidNotificationSettings() =>
      _channel.invokeMethod<void>('openAppNotificationSettings');

  Future<void> openWorkoutNotificationSettings() =>
      _channel.invokeMethod<void>('openWorkoutNotificationSettings');

  Future<bool> restoreAndroidNotificationPermission() async {
    final enabled =
        await _channel.invokeMethod<bool>('appNotificationsAllowed') ?? false;
    if (!enabled) return false;
    final preferences = await SharedPreferences.getInstance();
    return preferences.setBool(_notificationsKey, true);
  }

  Future<int?> workoutReminderTime() async {
    try {
      return await _channel.invokeMethod<int>('workoutReminderTime');
    } on MissingPluginException {
      return null;
    }
  }

  Future<Set<int>> workoutReminderDays() async {
    try {
      final days = await _channel.invokeListMethod<int>('workoutReminderDays');
      return days?.toSet() ?? {1, 2, 3, 4, 5, 6, 7};
    } on MissingPluginException {
      return {1, 2, 3, 4, 5, 6, 7};
    }
  }

  Future<bool> configureWorkoutReminder(
    int? minuteOfDay, {
    Set<int> days = const {1, 2, 3, 4, 5, 6, 7},
  }) async {
    if (kIsWeb) {
      await stopWebPush();
      final prefs = await SharedPreferences.getInstance();
      return prefs.setString(
        reminderBackupKey,
        await webReminderStorageValue(
          TrainingReminder(minuteOfDay, days.toList()..sort()),
        ),
      );
    }
    if (minuteOfDay != null) {
      final permitted = await _channel.invokeMethod<bool>(
        'requestNotificationsPermission',
      );
      if (permitted != true) return false;
    }
    await _channel.invokeMethod<void>('configureWorkoutReminder', {
      'minuteOfDay': minuteOfDay,
      'days': days.toList()..sort(),
    });
    return true;
  }

  Future<bool> needsRestAlarmPermission() async {
    try {
      return await _channel.invokeMethod<bool>('needsRestAlarmPermission') ??
          false;
    } on MissingPluginException {
      return false;
    } on PlatformException {
      return false;
    }
  }

  Future<void> openRestAlarmSettings() =>
      _channel.invokeMethod<void>('openRestAlarmSettings');

  static bool _checkedAtStartup = false;
  static int _resetGeneration = 0;

  Future<Map<String, dynamic>?> checkForUpdatesIfEnabled() async {
    if (_checkedAtStartup) return null;
    final generation = _resetGeneration;
    try {
      if (!(await load()).automaticUpdatesEnabled) return null;
      final release = await checkForUpdate();
      if (generation == _resetGeneration) {
        _checkedAtStartup = true;
        if (release['available'] == true) return release;
      }
    } catch (_) {
      // A failed background check should never prevent the app from opening.
    }
    return null;
  }

  Future<void> setAutomaticUpdatesEnabled(bool enabled) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setBool(_automaticUpdatesKey, enabled);
  }

  Future<Map<String, dynamic>> checkForUpdate() async {
    final response = await _channel.invokeMapMethod<String, dynamic>(
      'checkForUpdate',
    );
    if (response == null) {
      throw PlatformException(code: 'network_error');
    }
    return response;
  }

  Future<void> openReleasePage() =>
      _channel.invokeMethod<void>('openReleasePage');

  Future<int> startUpdateDownload(String url) async {
    final id = await _channel.invokeMethod<int>('startUpdateDownload', {
      'url': url,
    });
    if (id == null) throw PlatformException(code: 'download_failed');
    return id;
  }

  Future<Map<String, dynamic>> updateDownloadStatus(int id) async =>
      await _channel.invokeMapMethod<String, dynamic>('updateDownloadStatus', {
        'id': id,
      }) ??
      const {'status': 'failed'};

  Future<void> installUpdate(int id) =>
      _channel.invokeMethod<void>('installUpdate', {'id': id});
}
