import 'package:flutter/widgets.dart';

Future<void> stopWebPush() async {}

class WebPushSettings extends StatelessWidget {
  const WebPushSettings({super.key, required this.minute, required this.days});

  final int? minute;
  final Set<int> days;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
