// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'models.dart';
import 'performed_set_history.dart';

String performedSetDetails(PerformedSet set) {
  final number = NumberFormat('0.########', 'pt_BR');
  return [
    if (set.weight case final weight?) '${number.format(weight)} kg',
    if (set.reps case final reps?) '$reps rep.',
    if (set.seconds case final seconds?) '$seconds s',
    if (set.speed case final speed?) '${number.format(speed)} km/h',
    if (!set.hasValues) 'Valores não informados',
    if (set.hasValues && !set.measured)
      'Registro antigo · origem não confirmada',
  ].join(' · ');
}

Future<PerformedSet?> editPerformedSet(
  BuildContext context, {
  required Exercise exercise,
  required int ordinal,
  required PerformedSet? draft,
  required PerformedSetEntry? suggestion,
}) async {
  final form = GlobalKey<FormState>();
  final number = NumberFormat('0.########', 'pt_BR');
  num? first;
  num? second;
  String initial(num? value) =>
      value == null ? '' : value.toString().replaceAll('.', ',');
  final firstController = TextEditingController(
    text: initial(
      exercise.isTimed
          ? draft?.seconds
          : (draft == null ? exercise.weight : draft.weight),
    ),
  );
  final secondController = TextEditingController(
    text: initial(
      exercise.isTimed
          ? draft?.speed
          : (draft == null ? exercise.reps : draft.reps),
    ),
  );

  Widget field(
    String label,
    TextEditingController controller,
    bool decimal,
    ValueChanged<num?> save, {
    num? step,
    String? controlLabel,
  }) {
    num? parse(String input) => decimal
        ? double.tryParse(input.replaceAll(',', '.'))
        : int.tryParse(input);
    final input = TextFormField(
      controller: controller,
      decoration: InputDecoration(labelText: label),
      keyboardType: TextInputType.numberWithOptions(decimal: decimal),
      textInputAction: TextInputAction.next,
      validator: (value) {
        final input = value?.trim() ?? '';
        if (input.isEmpty) return null;
        final parsed = parse(input);
        return parsed != null && parsed.isFinite && parsed >= 0
            ? null
            : 'Informe um número válido a partir de zero.';
      },
      onSaved: (value) => save(parse(value?.trim() ?? '')),
    );
    if (step == null || controlLabel == null) return input;
    void adjust(bool increase) {
      final raw = controller.text.trim();
      final parsed = parse(raw);
      if (raw.isNotEmpty &&
          (parsed == null || !parsed.isFinite || parsed < 0)) {
        return;
      }
      if (raw.isEmpty && !increase) return;
      final current = parsed ?? 0;
      final next = increase ? current + step : current - step;
      final bounded = next < 0 ? 0 : next;
      controller.text = initial(decimal ? bounded.toDouble() : bounded.toInt());
      controller.selection = TextSelection.collapsed(
        offset: controller.text.length,
      );
    }

    return Row(
      children: [
        IconButton(
          tooltip: 'Diminuir $controlLabel',
          onPressed: () => adjust(false),
          icon: const Icon(Icons.remove_circle_outline_rounded),
        ),
        Expanded(child: input),
        IconButton(
          tooltip: 'Aumentar $controlLabel',
          onPressed: () => adjust(true),
          icon: const Icon(Icons.add_circle_outline_rounded),
        ),
      ],
    );
  }

  final navigator = Navigator.of(context, rootNavigator: true);
  final route = DialogRoute<PerformedSet>(
    context: context,
    themes: InheritedTheme.capture(from: context, to: navigator.context),
    builder: (dialogContext) => AlertDialog(
      scrollable: true,
      title: Text('Dados da série $ordinal'),
      content: Form(
        key: form,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (suggestion case final last?) ...[
              Text(
                'Última carga real: ${number.format(last.set.weight!)} kg '
                'em ${DateFormat('dd/MM/yyyy').format(last.record.date.toLocal())}',
              ),
              TextButton(
                onPressed: () {
                  firstController.text = initial(last.set.weight);
                  firstController.selection = TextSelection.collapsed(
                    offset: firstController.text.length,
                  );
                },
                child: const Text('Usar última carga'),
              ),
              const SizedBox(height: 12),
            ],
            if (exercise.isTimed) ...[
              field(
                'Tempo realizado (s)',
                firstController,
                false,
                (v) => first = v,
              ),
              const SizedBox(height: 12),
              field(
                'Velocidade real (km/h)',
                secondController,
                true,
                (v) => second = v,
              ),
              const SizedBox(height: 12),
              const Text(
                'Com o tempo em branco, será usado o tempo medido pelo cronômetro, se iniciado.',
              ),
            ] else ...[
              field(
                'Carga real (kg)',
                firstController,
                true,
                (v) => first = v,
                step: 0.5,
                controlLabel: 'Carga',
              ),
              const SizedBox(height: 12),
              field(
                'Repetições realizadas',
                secondController,
                false,
                (v) => second = v,
                step: 1,
                controlLabel: 'Repetições',
              ),
              const SizedBox(height: 12),
              const Text(
                'Deixe em branco os valores que não quiser registrar.',
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () {
            if (!form.currentState!.validate()) return;
            form.currentState!.save();
            Navigator.pop(
              dialogContext,
              PerformedSet(
                exerciseId: exercise.id,
                name: exercise.name,
                focus: exercise.focus,
                ordinal: ordinal,
                timed: exercise.isTimed,
                measured: true,
                weight: exercise.isTimed ? null : first?.toDouble(),
                reps: exercise.isTimed ? null : second?.toInt(),
                seconds: exercise.isTimed ? first?.toInt() : null,
                speed: exercise.isTimed ? second?.toDouble() : null,
              ),
            );
          },
          child: const Text('Salvar dados'),
        ),
      ],
    ),
  );
  try {
    return await navigator.push(route);
  } finally {
    // Route.completed waits for the reverse transition and widget removal.
    await route.completed;
    firstController.dispose();
    secondController.dispose();
  }
}

Future<void> showPerformedExercises(
  BuildContext context,
  WorkoutRecord record,
) {
  final byExercise = <String, List<PerformedSet>>{};
  for (final set in record.performedSets ?? const <PerformedSet>[]) {
    byExercise.putIfAbsent(set.exerciseId, () => []).add(set);
  }

  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (context) => FractionallySizedBox(
      heightFactor: 0.8,
      child: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
          children: [
            Text(record.name, style: Theme.of(context).textTheme.titleLarge),
            const SizedBox(height: 12),
            if (byExercise.isEmpty) ...[
              const Text('Esta sessão não tem detalhes por série.'),
              for (final name in record.performedExercises ?? const <String>[])
                ListTile(title: Text(name)),
            ],
            for (final sets in byExercise.values)
              ExpansionTile(
                title: Text(sets.last.name),
                subtitle: Text('${sets.length} séries registradas'),
                children: [
                  for (final set in sets)
                    ListTile(
                      title: Text('Série ${set.ordinal}'),
                      subtitle: Text(performedSetDetails(set)),
                    ),
                ],
              ),
          ],
        ),
      ),
    ),
  );
}
