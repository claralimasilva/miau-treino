import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  static const _downloadedTagKey = 'miau_last_downloaded_release_tag';

  static const notificationsKey = _notificationsKey;
  static const automaticUpdatesKey = _automaticUpdatesKey;

  Future<AppSettingsValues> load() async {
    final preferences = await SharedPreferences.getInstance();
    return AppSettingsValues(
      notificationsEnabled: preferences.getBool(_notificationsKey) ?? false,
      automaticUpdatesEnabled:
          preferences.getBool(_automaticUpdatesKey) ?? true,
    );
  }

  Future<void> clearNativeAppData() async {
    _resetGeneration++;
    _automaticCheck = null;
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

  static Future<void>? _automaticCheck;
  static int _resetGeneration = 0;

  Future<void> checkForUpdatesIfEnabled() {
    return _automaticCheck ??= _checkForUpdatesIfEnabled(_resetGeneration);
  }

  Future<void> _checkForUpdatesIfEnabled(int generation) async {
    try {
      final values = await load();
      if (!values.automaticUpdatesEnabled) return;
      final release = await checkForUpdate();
      if (release['available'] != true) return;
      final tag = release['tag'] as String? ?? '';
      if (tag.isEmpty || !await shouldDownloadTag(tag)) return;
      if (generation != _resetGeneration) return;
      await downloadAndInstall(release['downloadUrl'] as String);
      final preferences = await SharedPreferences.getInstance();
      if (generation != _resetGeneration) return;
      await preferences.setString(_downloadedTagKey, tag);
    } catch (_) {
      // A failed background check should never prevent the app from opening.
    }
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

  Future<bool> shouldDownloadTag(String tag) async {
    final preferences = await SharedPreferences.getInstance();
    return preferences.getString(_downloadedTagKey) != tag;
  }

  Future<void> rememberDownloadedTag(String tag) async {
    final preferences = await SharedPreferences.getInstance();
    await preferences.setString(_downloadedTagKey, tag);
  }

  Future<void> downloadAndInstall(String url) async {
    await _channel.invokeMethod<void>(
      'downloadAndInstallUpdate',
      <String, Object?>{'url': url},
    );
  }
}
