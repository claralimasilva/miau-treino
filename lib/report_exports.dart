import 'dart:convert';
import 'dart:typed_data';

import 'package:intl/intl.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'models.dart';
import 'performed_set_history.dart';
import 'training_report.dart';
import 'workout_rating.dart';
import 'workout_attendance.dart';

final _date = DateFormat('dd/MM/yyyy');
final _time = DateFormat('HH:mm');
final _shortDate = DateFormat('dd/MM');

const _pink = PdfColor.fromInt(0xffb2255d);
const _ink = PdfColor.fromInt(0xff2d1624);
const _softPink = PdfColor.fromInt(0xfffce8f0);
const _barTrack = PdfColor.fromInt(0xffefd2dd);

// A BOM helps spreadsheet apps detect UTF-8 even with Brazilian CSV settings.
Uint8List buildReportCsv(
  TrainingReport report, {
  GenderPreference gender = GenderPreference.undefined,
}) {
  final csv = StringBuffer(
    '\ufeffTreino;Data;Horário;Duração (minutos);Avaliação\r\n',
  );
  for (final record in report.records) {
    final date = record.date.toLocal();
    final name = _csvName(record.name);
    csv.write(
      '$name;${_date.format(date)};${_time.format(date)};${record.minutes};${_csvName(record.ratingLabel(gender))}\r\n',
    );
  }
  if (report.records.isNotEmpty) {
    csv.write(
      '\r\nGrupos musculares treinados no período;'
      '${report.trainedMuscleGroupSummary};;;\r\n',
    );
  }
  if (report.attendance.plans.isNotEmpty ||
      report.attendance.decisions.isNotEmpty) {
    csv.write(
      '\r\nFaltas em dias planejados;${report.absentDays.length};;;\r\n',
    );
    for (final day in report.absentDays) {
      csv.write('Faltou;${_date.format(parseWorkoutDay(day)!)};;;\r\n');
    }
  }
  return Uint8List.fromList(utf8.encode(csv.toString()));
}

String _csvName(String name) {
  // Quoting alone does not stop spreadsheet apps from evaluating formulas.
  final formula = RegExp(r'^(?:[\s\uFEFF]*[=+\-@＝＋－＠]|[\t\r\n])');
  final value = formula.hasMatch(name) ? "'$name" : name;
  return '"${value.replaceAll('"', '""')}"';
}

Future<Uint8List> buildReportPdf(
  TrainingReport report, {
  GenderPreference gender = GenderPreference.undefined,
}) {
  final pdf = pw.Document(title: 'Relatório de treinos', author: 'Miau Treino');
  final recent = [
    for (var index = 0; index < report.dailyCounts.length; index++)
      MapEntry(
        _shortDate.format(report.weekDay(index)),
        report.dailyCounts[index],
      ),
  ];
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(34),
      // The table can span many pages because the history has no entry limit.
      maxPages: report.records.length + report.absentDays.length + 2,
      footer: _footer,
      build: (context) => [
        _heading('Treinos realizados', 'Período: ${report.periodLabel}'),
        pw.SizedBox(height: 12),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _metric('Sessões', '${report.records.length}'),
            pw.SizedBox(width: 8),
            _metric('Este mês', '${report.monthCount}'),
            pw.SizedBox(width: 8),
            _metric('Tempo total', formatReportMinutes(report.totalMinutes)),
            pw.SizedBox(width: 8),
            _metric(
              'Média por treino',
              formatReportMinutes(report.averageMinutes),
            ),
          ],
        ),
        pw.SizedBox(height: 14),
        pw.Text(
          'Grupos musculares treinados: ${report.trainedMuscleGroupSummary}',
        ),
        pw.SizedBox(height: 14),
        pw.Text('Faltas em dias planejados: ${report.absentDays.length}'),
        if (report.absentDays.isNotEmpty)
          _detailTable(
            headers: const ['Data', 'Presença'],
            rows: [
              for (final day in report.absentDays)
                [_date.format(parseWorkoutDay(day)!), 'Faltou'],
            ],
            widths: const {},
          ),
        pw.SizedBox(height: 14),
        _chart('Últimos 7 dias', 'Sessões concluídas por dia', recent),
        pw.SizedBox(height: 16),
        pw.Header(level: 1, text: 'Sessões do histórico', textStyle: _bold(16)),
        if (report.records.isEmpty)
          pw.Text('Nenhuma sessão neste período.')
        else
          _detailTable(
            headers: const [
              'Treino',
              'Data',
              'Horário',
              'Duração',
              'Avaliação',
            ],
            rows: [
              for (final record in report.records)
                [
                  _pdfLabel(record.name, maxRunes: 140),
                  _date.format(record.date.toLocal()),
                  _time.format(record.date.toLocal()),
                  '${record.minutes} min',
                  record.ratingLabel(gender),
                ],
            ],
            widths: const {
              0: pw.FlexColumnWidth(2.5),
              4: pw.FlexColumnWidth(3.2),
              1: pw.FlexColumnWidth(1.5),
              2: pw.FlexColumnWidth(1.2),
              3: pw.FlexColumnWidth(1.2),
            },
          ),
      ],
    ),
  );
  return pdf.save();
}

String _setSource(PerformedSet set) => !set.hasValues
    ? 'Sem valores'
    : set.measured
    ? 'Registrado'
    : 'Legado (origem não confirmada)';

Uint8List buildSetReportCsv(Iterable<PerformedSetEntry> entries) {
  final csv = StringBuffer(
    '\ufeffID da sessão;ID da ficha;Treino;Data da sessão;'
    'ID do exercício;Exercício;Série;Tipo;Carga (kg);Repetições;Tempo (s);'
    'Velocidade (km/h);Origem\r\n',
  );
  for (final (:record, :set) in entries) {
    csv
      ..write(
        [
          _csvName(record.id ?? ''),
          _csvName(record.workoutId ?? ''),
          _csvName(record.name),
          record.date.toIso8601String(),
          _csvName(set.exerciseId),
          _csvName(set.name),
          set.ordinal,
          set.timed ? 'Tempo' : 'Repetições',
          if (set.weight case final weight?) _decimal(weight) else '',
          set.reps ?? '',
          set.seconds ?? '',
          if (set.speed case final speed?) _decimal(speed) else '',
          _csvName(_setSource(set)),
        ].join(';'),
      )
      ..write('\r\n');
  }
  return Uint8List.fromList(utf8.encode(csv.toString()));
}

Future<Uint8List> buildSetReportPdf(
  List<PerformedSetEntry> entries, {
  required String periodLabel,
}) {
  final pdf = pw.Document(title: 'Séries realizadas', author: 'Miau Treino');
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(34),
      maxPages: entries.length + 2,
      footer: _footer,
      build: (_) => [
        _heading('Séries realizadas', 'Período: $periodLabel'),
        pw.SizedBox(height: 12),
        if (entries.isEmpty)
          pw.Text('Nenhuma série disponível para este filtro.')
        else
          _detailTable(
            headers: const ['Sessão', 'Exercício', 'Série', 'Valores'],
            rows: [
              for (final (:record, :set) in entries)
                [
                  '${_date.format(record.date.toLocal())} '
                      '${_time.format(record.date.toLocal())}\n'
                      '${_pdfLabel(record.name, maxRunes: 80)}',
                  _pdfLabel(set.name, maxRunes: 100),
                  '${set.ordinal}',
                  [
                    if (set.weight case final weight?) '$weight kg',
                    if (set.reps case final reps?) '$reps rep.',
                    if (set.seconds case final seconds?) '$seconds s',
                    if (set.speed case final speed?) '$speed km/h',
                    if (!set.hasValues || !set.measured) _setSource(set),
                  ].join('\n'),
                ],
            ],
            widths: const {
              0: pw.FlexColumnWidth(2),
              1: pw.FlexColumnWidth(2),
              2: pw.FlexColumnWidth(0.8),
              3: pw.FlexColumnWidth(2),
            },
          ),
      ],
    ),
  );
  return pdf.save();
}

Uint8List buildPlanCsv(WorkoutPlanReport report) {
  final csv = StringBuffer(
    '\ufeffFicha;Exercício;Grupo muscular;Séries;Repetições;Carga (kg);Descanso (s);Duração (s);Velocidade (km/h)\r\n',
  );
  for (final workout in report.workouts) {
    final name = _csvName(workout.name);
    if (workout.exercises.isEmpty) csv.write('$name;;;;;;;;\r\n');
    for (final exercise in workout.exercises) {
      final values = [
        name,
        _csvName(exercise.name),
        _csvName(exercise.focus),
        exercise.showsSets ? '${exercise.completionCount}' : '',
        exercise.isTimed ? '' : '${exercise.reps}',
        exercise.isTimed ? '' : _weight(exercise),
        exercise.showsSets ? '${exercise.restSeconds}' : '',
        exercise.isTimed ? '${exercise.durationSeconds}' : '',
        exercise.isTimed && exercise.speedKmh > 0
            ? _decimal(exercise.speedKmh)
            : '',
      ];
      csv.write('${values.join(';')}\r\n');
    }
  }
  return Uint8List.fromList(utf8.encode(csv.toString()));
}

String _decimal(double value) => value.toString().replaceAll('.', ',');

String _weight(Exercise exercise) => _decimal(exercise.weight);

Future<Uint8List> buildPlanPdf(WorkoutPlanReport report) {
  final pdf = pw.Document(title: 'Fichas de treino', author: 'Miau Treino');
  pdf.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(34),
      maxPages: report.workouts.length + report.exerciseCount + 2,
      footer: _footer,
      build: (context) => [
        _heading('Fichas de treino', 'Exercícios planejados nas fichas salvas'),
        pw.SizedBox(height: 12),
        pw.Row(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            _metric('Fichas', '${report.workouts.length}'),
            pw.SizedBox(width: 8),
            _metric('Exercícios', '${report.exerciseCount}'),
            pw.SizedBox(width: 8),
            _metric('Séries planejadas', '${report.setCount}'),
          ],
        ),
        pw.SizedBox(height: 14),
        _chart(
          'Grupos musculares',
          'Exercícios nas fichas salvas',
          report.muscleCounts.entries.take(6).toList(),
        ),
        pw.SizedBox(height: 16),
        pw.Header(level: 1, text: 'Detalhes das fichas', textStyle: _bold(16)),
        if (report.workouts.isEmpty)
          pw.Text('Nenhuma ficha cadastrada.')
        else
          _detailTable(
            headers: const [
              'Ficha',
              'Exercício e grupo muscular',
              'Séries',
              'Reps.',
              'Carga (kg)',
              'Desc. (s)',
              'Tempo e velocidade',
            ],
            rows: [
              for (final workout in report.workouts)
                if (workout.exercises.isEmpty)
                  [
                    _pdfLabel(workout.name, maxRunes: 140),
                    'Sem exercícios',
                    '',
                    '',
                    '',
                    '',
                    '',
                  ]
                else
                  for (final exercise in workout.exercises)
                    [
                      _pdfLabel(workout.name, maxRunes: 140),
                      _pdfLabel(
                        '${exercise.name} - ${exercise.focus}',
                        maxRunes: 140,
                      ),
                      exercise.showsSets ? '${exercise.completionCount}' : '',
                      exercise.isTimed ? '' : '${exercise.reps}',
                      exercise.isTimed ? '' : _weight(exercise),
                      exercise.showsSets ? '${exercise.restSeconds}' : '',
                      exercise.isTimed ? exercise.timedSummary : '',
                    ],
            ],
            widths: const {
              0: pw.FlexColumnWidth(2),
              1: pw.FlexColumnWidth(3),
              2: pw.FlexColumnWidth(1),
              3: pw.FlexColumnWidth(1),
              4: pw.FlexColumnWidth(1),
              5: pw.FlexColumnWidth(1),
              6: pw.FlexColumnWidth(2),
            },
          ),
      ],
    ),
  );
  return pdf.save();
}

pw.Widget _footer(pw.Context context) => pw.Container(
  padding: const pw.EdgeInsets.only(top: 8),
  alignment: pw.Alignment.centerRight,
  child: pw.Text(
    'Miau Treino   |   ${context.pageNumber} / ${context.pagesCount}',
    style: const pw.TextStyle(color: _pink, fontSize: 9),
  ),
);

pw.Widget _heading(String title, String subtitle) => pw.Container(
  width: double.infinity,
  padding: const pw.EdgeInsets.all(20),
  decoration: pw.BoxDecoration(
    color: _pink,
    borderRadius: pw.BorderRadius.circular(14),
  ),
  child: pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.start,
    children: [
      pw.Text('MIAU TREINO', style: _bold(10, color: PdfColors.white)),
      pw.SizedBox(height: 5),
      pw.Text(title, style: _bold(26, color: PdfColors.white)),
      pw.SizedBox(height: 6),
      pw.Text(
        subtitle,
        style: const pw.TextStyle(color: PdfColors.white, fontSize: 11),
      ),
    ],
  ),
);

pw.Widget _detailTable({
  required List<String> headers,
  required List<List<String>> rows,
  required Map<int, pw.TableColumnWidth> widths,
}) => pw.TableHelper.fromTextArray(
  headers: headers,
  data: rows,
  columnWidths: widths,
  headerDecoration: const pw.BoxDecoration(color: _pink),
  headerStyle: _bold(10, color: PdfColors.white),
  cellStyle: const pw.TextStyle(color: _ink, fontSize: 10),
  cellPadding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 7),
  oddRowDecoration: const pw.BoxDecoration(color: _softPink),
  border: null,
);

pw.Widget _metric(String label, String value) => pw.Expanded(
  child: pw.Container(
    padding: const pw.EdgeInsets.all(10),
    decoration: pw.BoxDecoration(
      color: _softPink,
      borderRadius: pw.BorderRadius.circular(9),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(label, style: const pw.TextStyle(color: _ink, fontSize: 9)),
        pw.SizedBox(height: 4),
        pw.Text(value, style: _bold(15, color: _pink)),
      ],
    ),
  ),
);

pw.Widget _chart(
  String title,
  String caption,
  List<MapEntry<String, int>> data,
) {
  final maxCount = data.fold(
    1,
    (max, entry) => entry.value > max ? entry.value : max,
  );
  return pw.Container(
    padding: const pw.EdgeInsets.all(12),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: _barTrack),
      borderRadius: pw.BorderRadius.circular(10),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Text(title, style: _bold(13)),
        pw.SizedBox(height: 4),
        pw.Text(caption, style: const pw.TextStyle(color: _ink, fontSize: 9)),
        pw.SizedBox(height: 8),
        if (data.isEmpty)
          pw.Text(
            'Sem grupos cadastrados.',
            style: const pw.TextStyle(fontSize: 9),
          ),
        for (final entry in data)
          pw.Padding(
            padding: const pw.EdgeInsets.symmetric(vertical: 2),
            child: pw.Row(
              children: [
                pw.SizedBox(
                  width: 86,
                  child: pw.Text(
                    _pdfLabel(entry.key, maxRunes: 17),
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
                pw.Expanded(
                  child: pw.LayoutBuilder(
                    builder: (_, constraints) => pw.Container(
                      width: constraints!.maxWidth,
                      height: 6,
                      color: _barTrack,
                      alignment: pw.Alignment.centerLeft,
                      child: pw.Container(
                        width: constraints.maxWidth * entry.value / maxCount,
                        height: 6,
                        color: _pink,
                      ),
                    ),
                  ),
                ),
                pw.SizedBox(width: 6),
                pw.SizedBox(
                  width: 23,
                  child: pw.Text(
                    '${entry.value}',
                    textAlign: pw.TextAlign.right,
                    style: const pw.TextStyle(fontSize: 8),
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );
}

pw.TextStyle _bold(double size, {PdfColor color = _ink}) =>
    pw.TextStyle(color: color, fontSize: size, fontWeight: pw.FontWeight.bold);

// The built-in PDF fonts work offline and cover Latin-1, including Portuguese.
// The CSV preserves characters outside this repertoire.
String _pdfLabel(String label, {required int maxRunes}) {
  final clean = label.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = clean.runes.take(maxRunes + 1).toList();
  final supported = String.fromCharCodes(
    runes.take(maxRunes).map((rune) => rune >= 32 && rune <= 255 ? rune : 63),
  );
  return runes.length > maxRunes ? '$supported...' : supported;
}
