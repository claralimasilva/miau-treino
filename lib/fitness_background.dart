import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'cloud_client.dart';
import 'fitness_connect.dart';
import 'fitness_consent.dart';
import 'fitness_publish.dart';
import 'fitness_session.dart';
import 'models.dart';
import 'training_store.dart';

const _background = MethodChannel('com.clara.miautreino/fitness_background');

Future<void> _guardNative() async {
  if (await _background.invokeMethod<bool>('guard') != true) {
    throw const CloudFailure('Sincronização em segundo plano interrompida.');
  }
}

/// Read-only auth client. Never renew the shared refresh token, never sign out
/// another engine, and never copy credentials to native preferences.
class _BackgroundCloud extends MiauCloud {
  _BackgroundCloud(super.client, this.owner)
    : super(persistSession: false, secure: const FlutterSecureStorage());

  final String owner;

  Future<void> readValidSession() async {
    await _guardNative();
    final raw = await secure.read(key: MiauCloud.sessionKey);
    final value = raw == null ? null : jsonDecode(raw);
    if (value is! Map ||
        value['user'] is! Map ||
        (value['user'] as Map)['id'] != owner ||
        value['access_token'] is! String ||
        value['local_expiry'] is! num ||
        (value['local_expiry'] as num) <=
            DateTime.now().millisecondsSinceEpoch + 60000) {
      session = null;
      throw const CloudFailure('Sessão expirada ou conta alterada.');
    }
    session = {
      'user': {'id': owner},
      'access_token': value['access_token'],
      'local_expiry': value['local_expiry'],
    };
    await _guardNative();
  }

  @override
  Future<Map<String, String>> headers() async {
    if (userId != owner) throw const CloudFailure('Conta indisponível.');
    await readValidSession();
    return {
      'apikey': cloudKey,
      'Authorization': 'Bearer ${session!['access_token']}',
      'Content-Type': 'application/json',
      'Prefer': 'return=representation',
    };
  }
}

class _BackgroundConnect extends FitnessConnect {
  const _BackgroundConnect();

  @override
  Future<FitnessStatus> status() async {
    await _guardNative();
    return const FitnessStatus(
      availability: FitnessAvailability.available,
      exerciseGranted: true,
      backgroundAvailable: true,
      backgroundGranted: true,
    );
  }

  @override
  Future<List<FitnessSession>> readRecentSessions() async {
    final records = await _background.invokeListMethod<Object?>('records');
    if (records == null) throw const CloudFailure('Leitura indisponível.');
    return FitnessSession.parseAll(records, now: DateTime.now().toUtc());
  }
}

Future<List<WorkoutRecord>?> _history() async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.reload();
  if (prefs.containsKey(TrainingStore.activeSessionKey) ||
      prefs.containsKey(TrainingStore.restoreJournalKey)) {
    return null;
  }
  final raw = prefs.getString('miau_treino_data_v1');
  if (raw == null) return const [];
  final decoded = TrainingData.decodeReport(raw);
  if (decoded.skipped != 0) return null;
  return decoded.data.history;
}

Future<void> runFitnessBackground() async {
  var success = false;
  final httpClient = http.Client();
  try {
    final lease = await _background.invokeMapMethod<String, dynamic>('begin');
    final owner = lease?['owner'];
    final activated = lease?['activated'];
    if (owner is! String || activated is! int) return;
    final cloud = _BackgroundCloud(httpClient, owner);
    await cloud.readValidSession();
    final consent = await FitnessConsentStore(cloud).load(owner);
    if (consent == null ||
        consent.mode != FitnessCheckinMode.automatic ||
        consent.activatedAt.millisecondsSinceEpoch != activated) {
      return;
    }
    const connect = _BackgroundConnect();
    final sessions = await connect.readRecentSessions();
    var attempted = 0;
    for (final session in sessions.reversed) {
      if (attempted >= 3) break;
      await _guardNative();
      final history = await _history();
      if (history == null) break;
      if (!consent.allowsAutomatic(
            session,
            currentUser: owner,
            exerciseGranted: true,
            now: DateTime.now().toUtc(),
          ) ||
          possiblySameWorkout(session, history)) {
        continue;
      }
      attempted++;
      final receipt = await publishFitnessSession(
        cloud: cloud,
        connect: connect,
        consent: consent,
        session: session,
        groups: consent.groups,
        automatic: true,
      );
      if (receipt.published || receipt.deleted) {
        await _background.invokeMethod<void>('confirm', {
          'hash': fitnessSessionKey(
            owner,
            session,
          ).substring('fitness:'.length),
        });
      }
    }
    success = true;
  } catch (_) {
    // WorkManager backs off. Never emit credentials or health records to logs.
  } finally {
    httpClient.close();
    try {
      await _background.invokeMethod<void>('finish', {'success': success});
    } catch (_) {
      // The native lease or engine may already have been cancelled.
    }
  }
}
