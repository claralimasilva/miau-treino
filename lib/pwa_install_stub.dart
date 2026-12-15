import 'package:flutter/widgets.dart';

class PwaInstallNotice extends StatelessWidget {
  const PwaInstallNotice({super.key, this.inSettings = false});
  final bool inSettings;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
