import 'dart:typed_data';
import 'dart:ui' as ui;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

import 'models.dart';
import 'web_card_share.dart';
import 'training_theme.dart';
import 'gymiau_compose.dart';
import 'workout_rating.dart';
import 'weather_controller.dart';
import 'weather_service.dart';

class ShareWorkoutCard extends StatelessWidget {
  const ShareWorkoutCard({
    required this.workoutName,
    required this.muscleGroups,
    required this.durationMinutes,
    this.rating,
    this.workoutDate,
    this.showDuration = true,
    this.weatherTemperature,
    this.weatherLocality,
    this.gender = GenderPreference.undefined,
    super.key,
  });

  final String workoutName;
  final List<String> muscleGroups;
  final int durationMinutes;
  final DateTime? workoutDate;
  final bool showDuration;
  final String? weatherTemperature;
  final String? weatherLocality;
  final WorkoutRating? rating;
  final GenderPreference gender;

  static const _cardWidth = 250.0;
  @override
  Widget build(BuildContext context) {
    final groups = muscleGroups.isEmpty
        ? 'Treino completo'
        : muscleGroups.join(', ');
    return Semantics(
      label:
          '$workoutName. Grupos trabalhados: $groups. '
          '${workoutDate == null ? '' : DateFormat('dd/MM/yyyy').format(workoutDate!.toLocal())}. '
          '${showDuration ? 'Tempo de treino: $durationMinutes minutos. ' : ''}'
          '${rating?.describe(gender) ?? ''}'
          '${weatherTemperature == null ? '' : ' Temperatura atual: $weatherTemperature${weatherLocality == null ? '' : ', $weatherLocality'}. Clima: Open-Meteo.'}',
      excludeSemantics: true,
      child: SizedBox(
        width: _cardWidth,
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: MediaQuery.withNoTextScaling(child: _buildArtwork(context)),
        ),
      ),
    );
  }

  Widget _buildArtwork(BuildContext context) => SizedBox(
    width: _cardWidth,
    child: Container(
      clipBehavior: Clip.antiAliasWithSaveLayer,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(28),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [context.workoutArtworkTop, context.workoutArtworkBottom],
        ),
      ),
      child: Stack(
        children: [
          const Positioned(
            top: -42,
            right: -28,
            child: _GlowCircle(size: 156, opacity: 0.12),
          ),
          const Positioned(
            bottom: 30,
            left: -50,
            child: _GlowCircle(size: 142, opacity: 0.08),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 42,
                      height: 42,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.18),
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: const Icon(
                        Icons.pets_rounded,
                        color: Colors.white,
                        size: 24,
                      ),
                    ),
                    const Spacer(),
                    const Text(
                      'MIAU TREINO',
                      style: TextStyle(
                        color: Colors.white,
                        fontSize: 10,
                        fontFamily: 'Nunito',
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.2,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                const Text(
                  'TREINO CONCLUÍDO',
                  style: TextStyle(
                    color: Color(0xFFFFD7E4),
                    fontSize: 10,
                    fontFamily: 'Nunito',
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1.4,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  workoutName,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 27,
                    fontFamily: 'Quicksand',
                    fontWeight: FontWeight.w700,
                    height: 1.08,
                  ),
                ),
                if (workoutDate != null) ...[
                  const SizedBox(height: 5),
                  Text(
                    DateFormat('dd/MM/yyyy').format(workoutDate!.toLocal()),
                    style: const TextStyle(color: Colors.white, fontSize: 12),
                  ),
                ],
                if (weatherTemperature case final temperature?) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      const Icon(
                        Icons.thermostat_outlined,
                        color: Colors.white,
                        size: 17,
                      ),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          [
                            'Agora: $temperature',
                            if (weatherLocality != null) weatherLocality!,
                          ].join(' · '),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const Text(
                    'Clima: Open-Meteo',
                    style: TextStyle(color: Colors.white, fontSize: 9),
                  ),
                ],
                const SizedBox(height: 12),
                const Text(
                  'GRUPOS TRABALHADOS',
                  style: TextStyle(
                    color: Color(0xFFFFD7E4),
                    fontSize: 9,
                    fontFamily: 'Nunito',
                    fontWeight: FontWeight.w600,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: muscleGroups.isEmpty
                      ? [_groupChip('Treino completo')]
                      : muscleGroups.map(_groupChip).toList(),
                ),
                if (rating case final assessment?) ...[
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Image.asset(
                        'assets/images/gatos/pose-${assessment.energy.index}.webp',
                        width: 88,
                        height: 76,
                        fit: BoxFit.contain,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          assessment.describe(gender),
                          style: const TextStyle(
                            fontFamily: 'Nunito',
                            fontWeight: FontWeight.w600,
                            color: Colors.white,
                            fontSize: 12,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
                if (showDuration) ...[
                  const SizedBox(height: 16),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.timer_rounded,
                          color: Color(0xFFD84678),
                          size: 22,
                        ),
                        const SizedBox(width: 10),
                        const Expanded(
                          child: Text(
                            'TEMPO DE TREINO',
                            style: TextStyle(
                              color: Color(0xFF80646F),
                              fontSize: 9,
                              fontFamily: 'Nunito',
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: FittedBox(
                            alignment: Alignment.centerRight,
                            fit: BoxFit.scaleDown,
                            child: Text(
                              '$durationMinutes min',
                              style: const TextStyle(
                                color: Color(0xFF302630),
                                fontSize: 21,
                                fontFamily: 'Quicksand',
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 7),
                const Center(
                  child: Text(
                    'Um passo de cada vez 🐾',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 11,
                      fontFamily: 'Nunito',
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );

  Widget _groupChip(String label) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: 0.16),
      border: Border.all(color: Colors.white.withValues(alpha: 0.24)),
      borderRadius: BorderRadius.circular(30),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(
        color: Colors.white,
        fontSize: 10,
        fontFamily: 'Nunito',
        fontWeight: FontWeight.w600,
      ),
    ),
  );
}

class _GlowCircle extends StatelessWidget {
  const _GlowCircle({required this.size, required this.opacity});

  final double size;
  final double opacity;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(
      color: Colors.white.withValues(alpha: opacity),
      shape: BoxShape.circle,
    ),
  );
}

Future<void> showWorkoutShareDialog(
  BuildContext context,
  WorkoutRecord record,
  GenderPreference gender, {
  bool justFinished = false,
}) {
  final weatherController = WeatherScope.maybeOf(context);
  final observation = weatherController?.freshSnapshot;
  return showDialog<void>(
    context: context,
    barrierDismissible: !justFinished,
    builder: (_) => _WorkoutShareDialog(
      record: record,
      gender: gender,
      justFinished: justFinished,
      weather: observation,
      weatherController: weatherController,
    ),
  );
}

class _WorkoutShareDialog extends StatefulWidget {
  const _WorkoutShareDialog({
    required this.record,
    required this.gender,
    required this.justFinished,
    this.weather,
    this.weatherController,
  });

  final WorkoutRecord record;
  final GenderPreference gender;
  final bool justFinished;
  final WeatherSnapshot? weather;
  final WeatherController? weatherController;

  @override
  State<_WorkoutShareDialog> createState() => _WorkoutShareDialogState();
}

class _WorkoutShareDialogState extends State<_WorkoutShareDialog> {
  final _cardKey = GlobalKey();
  bool _showDuration = true;
  bool _showWeather = false;
  bool _showWeatherLocality = false;
  bool _fetchingWeather = false;
  late WeatherSnapshot? _weather = widget.weather;
  bool _sharing = false;
  String? _message;

  Future<void> _setWeatherVisible(bool value) async {
    if (_sharing || _fetchingWeather) return;
    if (!value) {
      setState(() {
        _showWeather = false;
        _showWeatherLocality = false;
      });
      return;
    }
    final current = widget.weatherController?.freshSnapshot;
    if (current != null) {
      setState(() {
        _weather = current;
        _showWeather = true;
      });
      return;
    }
    // A workout may outlast the hourly cache. The controller enforces the
    // foreground-only interval, without asking for a new permission.
    final controller = widget.weatherController;
    if (controller == null || controller.mode == WeatherMode.off) return;
    setState(() => _fetchingWeather = true);
    await controller.refresh();
    if (!mounted) return;
    final updated = controller.freshSnapshot;
    setState(() {
      _fetchingWeather = false;
      _weather = updated;
      _showWeather = updated != null;
      _message = updated == null
          ? 'Temperatura indisponível. Confira o clima em Hoje.'
          : null;
    });
  }

  Future<Uint8List> _captureCard() async {
    await WidgetsBinding.instance.endOfFrame;
    final boundary = _cardKey.currentContext?.findRenderObject();
    if (boundary is! RenderRepaintBoundary) {
      throw StateError('Card indisponível');
    }
    final image = await boundary.toImage(pixelRatio: 3);
    final bytes = await image
        .toByteData(format: ui.ImageByteFormat.png)
        .whenComplete(image.dispose);
    if (bytes == null) throw StateError('PNG indisponível');
    return bytes.buffer.asUint8List(bytes.offsetInBytes, bytes.lengthInBytes);
  }

  Future<void> _share() async {
    if (_sharing) return;
    setState(() {
      _sharing = true;
      _message = null;
    });
    try {
      final bytes = await _captureCard();
      if (!mounted || ModalRoute.of(context)?.isCurrent != true) return;
      if (kIsWeb) {
        if (!mounted) return;
        await showPreparedWebCard(
          context,
          bytes,
          filename: 'miau-treino.png',
          text: 'Treino concluído no Miau Treino',
        );
        return;
      }
      await SharePlus.instance.share(
        ShareParams(
          files: [XFile.fromData(bytes, mimeType: 'image/png')],
          fileNameOverrides: ['miau-treino.png'],
          downloadFallbackEnabled: true,
          text: 'Treino concluído no Miau Treino 🐾',
          title: 'Compartilhar treino',
        ),
      );
    } catch (_) {
      if (mounted) {
        setState(() => _message = 'Não foi possível preparar o card agora.');
      }
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  Future<void> _publishGymiau() async {
    final id = widget.record.id;
    if (_sharing || id == null) return;
    setState(() {
      _sharing = true;
      _message = null;
    });
    try {
      await showGymiauComposer(
        context,
        captureWorkoutCard: _captureCard,
        sessionId: id,
        onMessage: (message) => setState(() => _message = message),
      );
    } finally {
      if (mounted) setState(() => _sharing = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.record;
    return AlertDialog(
      title: Text(
        widget.justFinished ? 'Treino concluído! 🎉' : 'Compartilhar treino',
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.justFinished)
              Text(
                'Você concluiu ${record.name} em ${record.minutes} min. Mandou bem!',
                textAlign: TextAlign.center,
              ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Mostrar duração'),
              value: _showDuration,
              onChanged: _sharing
                  ? null
                  : (value) => setState(() => _showDuration = value),
            ),
            if (_weather != null ||
                (widget.weatherController?.mode ?? WeatherMode.off) !=
                    WeatherMode.off)
              SwitchListTile(
                key: const ValueKey('share-weather-temperature'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Mostrar temperatura'),
                subtitle: Text(
                  _fetchingWeather
                      ? 'Buscando clima…'
                      : _weather != null
                      ? 'Agora: ${_weather!.temperature}'
                      : 'Consultar temperatura atual',
                ),
                value: _showWeather,
                onChanged: _sharing || _fetchingWeather
                    ? null
                    : _setWeatherVisible,
              ),
            if (_showWeather && _weather?.locality != null)
              SwitchListTile(
                key: const ValueKey('share-weather-locality'),
                contentPadding: EdgeInsets.zero,
                title: const Text('Mostrar localização'),
                subtitle: Text(_weather!.locality!),
                value: _showWeatherLocality,
                onChanged: _sharing
                    ? null
                    : (value) => setState(() => _showWeatherLocality = value),
              ),
            RepaintBoundary(
              key: _cardKey,
              child: ShareWorkoutCard(
                workoutName: record.name,
                muscleGroups: [
                  for (final group in record.muscleGroups ?? const <String>[])
                    if (group.isNotEmpty)
                      group[0].toUpperCase() + group.substring(1),
                ],
                rating: record.rating,
                gender: widget.gender,
                durationMinutes: record.minutes,
                workoutDate: record.date,
                showDuration: _showDuration,
                weatherTemperature: _showWeather ? _weather?.temperature : null,
                weatherLocality: _showWeather && _showWeatherLocality
                    ? _weather?.locality
                    : null,
              ),
            ),
          ],
        ),
      ),
      actionsPadding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      actions: [
        Column(
          crossAxisAlignment: CrossAxisAlignment.end,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_message case final message?) ...[
              Semantics(liveRegion: true, child: Text(message)),
              const SizedBox(height: 12),
            ],
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 8,
              runSpacing: 8,
              children: [
                TextButton(
                  onPressed: _sharing ? null : () => Navigator.pop(context),
                  child: const Text('Feito'),
                ),
                if (record.id != null && record.workoutId != null)
                  OutlinedButton.icon(
                    onPressed: _sharing || _fetchingWeather
                        ? null
                        : _publishGymiau,
                    icon: const Icon(Icons.groups_rounded),
                    label: const Text('Compartilhar no GymCats'),
                  ),
                FilledButton.icon(
                  onPressed: _sharing || _fetchingWeather ? null : _share,
                  icon: const Icon(Icons.ios_share_rounded),
                  label: const Text('Compartilhar card'),
                ),
              ],
            ),
          ],
        ),
      ],
    );
  }
}
