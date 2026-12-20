// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'exercise_catalog.dart';

export 'exercise_catalog.dart' show ExerciseName, suggestedTimedSets;

Future<ExerciseName?> pickExerciseName(BuildContext context) =>
    showDialog<ExerciseName>(
      context: context,
      builder: (_) => const _ExercisePicker(),
    );

class _ExercisePicker extends StatefulWidget {
  const _ExercisePicker();

  @override
  State<_ExercisePicker> createState() => _ExercisePickerState();
}

class _ExercisePickerState extends State<_ExercisePicker> {
  var _query = '';

  String _count(int count) => count == 1 ? '1 exercício' : '$count exercícios';

  Widget _exerciseTile(ExerciseName exercise, {bool showGroup = false}) =>
      ListTile(
        key: ValueKey('exercise-option-${exercise.name}'),
        title: Text(exercise.name),
        subtitle: showGroup ? Text(exercise.focus) : null,
        onTap: () => Navigator.pop(context, exercise),
      );

  Widget _familyTile(String key, String label, List<ExerciseName> entries) =>
      ExpansionTile(
        key: PageStorageKey('exercise-family-$key'),
        tilePadding: const EdgeInsetsDirectional.only(start: 12, end: 4),
        title: Text(label),
        subtitle: Text(_count(entries.length)),
        children: [for (final exercise in entries) _exerciseTile(exercise)],
      );

  Widget _groupTile(ExerciseCatalogGroup group) => ExpansionTile(
    key: PageStorageKey('exercise-group-${group.focus}'),
    tilePadding: const EdgeInsetsDirectional.only(start: 4, end: 4),
    title: Text(group.focus),
    subtitle: Text(_count(group.count)),
    children: [
      for (final family in group.families)
        _familyTile(family.id, family.label, family.entries),
      if (group.families.isNotEmpty && group.unclassified.isNotEmpty)
        _familyTile(
          'other-${group.focus}',
          'Outros exercícios',
          group.unclassified,
        )
      else
        for (final exercise in group.unclassified) _exerciseTile(exercise),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final searching = _query.isNotEmpty;
    final matches = searching
        ? searchExerciseCatalog(_query)
        : const <ExerciseName>[];

    return AlertDialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      titlePadding: const EdgeInsets.fromLTRB(18, 18, 18, 8),
      contentPadding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      actionsPadding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      title: const Text('Adicionar exercício'),
      content: SizedBox(
        width: 420,
        height: 320,
        child: Column(
          children: [
            TextField(
              decoration: const InputDecoration(
                labelText: 'Buscar por nome ou grupo muscular',
                prefixIcon: Icon(Icons.search_rounded),
              ),
              onChanged: (value) => setState(() => _query = value.trim()),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: !searching
                  ? ListView.builder(
                      key: const PageStorageKey('exercise-picker-groups'),
                      itemCount: exerciseCatalogGroups.length,
                      itemBuilder: (context, index) =>
                          _groupTile(exerciseCatalogGroups[index]),
                    )
                  : matches.isEmpty
                  ? const Center(child: Text('Nenhum exercício encontrado.'))
                  : ListView.builder(
                      key: const ValueKey('exercise-picker-search-results'),
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      itemCount: matches.length,
                      itemBuilder: (context, index) =>
                          _exerciseTile(matches[index], showGroup: true),
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, (
            name: _query,
            focus: '',
            durationSeconds: 0,
          )),
          child: const Text('Escrever nome personalizado'),
        ),
      ],
    );
  }
}
