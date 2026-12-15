import 'package:flutter/widgets.dart';
import 'training_store.dart';

class PwaUpdateNotice extends StatelessWidget {
  const PwaUpdateNotice({
    super.key,
    required this.store,
    this.inSettings = false,
  });

  final TrainingStore store;
  final bool inSettings;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
