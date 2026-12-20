import 'dart:convert';

import 'cloud_client.dart';
import 'fitness_session.dart';
import 'fitness_work.dart';

enum FitnessCheckinMode { manual, automatic }

/// Local-only consent. A reading permission alone never allows publication.
class FitnessConsent {
  FitnessConsent({
    required this.user,
    required this.mode,
    required this.activatedAt,
    required Set<String> groups,
  }) : groups = Set.unmodifiable(groups);

  final String user;
  final FitnessCheckinMode mode;
  final DateTime activatedAt;
  final Set<String> groups;

  bool allowsAutomatic(
    FitnessSession session, {
    required String currentUser,
    required bool exerciseGranted,
    required DateTime now,
  }) =>
      exerciseGranted &&
      user == currentUser &&
      mode == FitnessCheckinMode.automatic &&
      groups.isNotEmpty &&
      !activatedAt.isAfter(now) &&
      !session.start.isBefore(activatedAt) &&
      !session.end.isAfter(now);

  Set<String> destinations(Set<String> currentMemberships) =>
      groups.intersection(currentMemberships);

  Map<String, Object> toJson() => {
    'user': user,
    'mode': mode.name,
    'activatedAt': activatedAt.toUtc().toIso8601String(),
    'groups': groups.toList()..sort(),
  };

  static FitnessConsent? parse(Object? raw, String user) {
    if (raw is! Map || raw['user'] != user) return null;
    final mode = switch (raw['mode']) {
      'manual' => FitnessCheckinMode.manual,
      'automatic' => FitnessCheckinMode.automatic,
      _ => null,
    };
    final activated = raw['activatedAt'];
    final groups = raw['groups'];
    if (mode == null || activated is! String || groups is! List) return null;
    final timestamp = DateTime.tryParse(activated);
    final ids = groups.whereType<String>().toSet();
    if (timestamp == null ||
        !timestamp.isUtc ||
        ids.isEmpty ||
        ids.length != groups.length ||
        ids.length > 30 ||
        ids.any(
          (id) => !RegExp(
            r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
          ).hasMatch(id),
        )) {
      return null;
    }
    return FitnessConsent(
      user: user,
      mode: mode,
      activatedAt: timestamp,
      groups: ids,
    );
  }
}

class FitnessConsentStore {
  const FitnessConsentStore(this.cloud);
  final MiauCloud cloud;

  Future<FitnessConsent?> load(String user) async {
    if (cloud.userId != user) return null;
    final raw = await cloud.secure.read(key: MiauCloud.fitnessConsentKey);
    if (raw == null || cloud.userId != user) return null;
    try {
      return FitnessConsent.parse(jsonDecode(raw), user);
    } on FormatException {
      return null;
    }
  }

  Future<void> save(FitnessConsent consent) async {
    if (cloud.userId != consent.user) {
      throw const CloudFailure('A conta mudou. Tente novamente.');
    }
    await const FitnessWork().stop();
    await cloud.secure.write(
      key: MiauCloud.fitnessConsentKey,
      value: jsonEncode(consent.toJson()),
    );
    if (cloud.userId != consent.user) {
      await clear();
      throw const CloudFailure('A conta mudou. Tente novamente.');
    }
  }

  Future<void> clear() async {
    await const FitnessWork().stop();
    await cloud.secure.delete(key: MiauCloud.fitnessConsentKey);
  }
}
