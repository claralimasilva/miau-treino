import 'dart:convert';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:crypto/crypto.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'cloud_client.dart';
import 'fitness_connect.dart';
import 'fitness_consent.dart';
import 'fitness_session.dart';
import 'gymiau_client.dart';
import 'gymiau_compose.dart';
import 'gymiau_posts.dart';
import 'models.dart';

String fitnessSessionKey(String user, FitnessSession session) =>
    'fitness:${sha256.convert(utf8.encode('$user\u0000${session.origin}\u0000${session.id}'))}';

bool possiblySameWorkout(
  FitnessSession session,
  Iterable<WorkoutRecord> history,
) {
  for (final record in history) {
    if (record.minutes <= 0) continue;
    final time = record.date.toUtc();
    final tolerance = Duration(minutes: record.minutes + 5);
    if (time.isAfter(session.start.subtract(tolerance)) &&
        time.isBefore(session.end.add(tolerance))) {
      return true;
    }
  }
  return false;
}

Future<Uint8List> _card(FitnessSession session) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  canvas.drawRect(
    const Rect.fromLTWH(0, 0, 480, 360),
    Paint()..color = const Color(0xFFFFE8EF),
  );
  void line(String text, double y, double size, {bool bold = false}) {
    final painter = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(
          fontFamily: 'Nunito',
          color: const Color(0xFF71213D),
          fontSize: size,
          fontWeight: bold ? FontWeight.w700 : FontWeight.w600,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 2,
    )..layout(maxWidth: 416);
    painter.paint(canvas, Offset(32, y));
    painter.dispose();
  }

  final day = session.start.toUtc().subtract(const Duration(hours: 3));
  final date =
      '${day.day.toString().padLeft(2, '0')}/${day.month.toString().padLeft(2, '0')}/${day.year}';
  line('GYMIAU · CHECK-IN', 26, 23, bold: true);
  line(session.label, 82, 36, bold: true);
  line('${session.duration.inMinutes} min · $date', 180, 25);
  line('Origem: Samsung Health', 234, 21);
  line('Registro importado, sem verificação independente.', 279, 18);
  final picture = recorder.endRecording();
  try {
    final image = await picture.toImage(480, 360);
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      if (bytes == null) {
        throw const CloudFailure('Não foi possível gerar o card.');
      }
      return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
    } finally {
      image.dispose();
    }
  } finally {
    picture.dispose();
  }
}

Future<GymiauPostReceipt> publishFitnessSession({
  required MiauCloud cloud,
  required FitnessConnect connect,
  required FitnessConsent consent,
  required FitnessSession session,
  required Set<String> groups,
  required bool automatic,
}) async {
  final store = FitnessConsentStore(cloud);
  Future<void> guard() async {
    if (cloud.userId != consent.user ||
        !(await connect.status()).exerciseGranted) {
      throw const CloudFailure('Conta ou permissão mudou.');
    }
    final current = await store.load(consent.user);
    if (current == null ||
        current.activatedAt != consent.activatedAt ||
        current.mode != consent.mode ||
        groups.isEmpty ||
        !current.groups.containsAll(groups) ||
        (automatic &&
            !current.allowsAutomatic(
              session,
              currentUser: consent.user,
              exerciseGranted: true,
              now: DateTime.now().toUtc(),
            ))) {
      throw const CloudFailure('Autorização alterada. Revise os grupos.');
    }
    if (cloud.userId != consent.user) {
      throw const CloudFailure('A conta mudou.');
    }
  }

  await guard();
  final latest = await connect.readRecentSessions();
  if (!latest.any(
    (item) =>
        item.id == session.id &&
        item.origin == session.origin &&
        item.start == session.start &&
        item.end == session.end &&
        item.exerciseType == session.exerciseType,
  )) {
    throw const CloudFailure('O exercício mudou. Sincronize novamente.');
  }
  final state = await GymiauClient(cloud).load(consent.user);
  if (!state.groups.map((group) => group.id).toSet().containsAll(groups)) {
    throw const CloudFailure('Os grupos mudaram. Revise os destinos.');
  }
  final image = await _card(session);
  final archive = await prepareGymiauArchive(image, workout: true);
  return GymiauPosts(cloud).publish(
    user: consent.user,
    draftId: GymiauClient.newGroupId(),
    image: image,
    archive: archive,
    mime: 'image/png',
    caption:
        'Check-in importado do Samsung Health. Não verificado de forma independente.',
    sessionId: fitnessSessionKey(consent.user, session),
    fitnessGroups: groups,
    fitnessStart: session.start,
    beforeFitnessPublish: guard,
  );
}
