import 'package:flutter/widgets.dart';

Future<void> stopWebPush() async {}

class WebReminderNotice extends StatelessWidget {
  const WebReminderNotice({
    super.key,
    required this.onOpenAccount,
    required this.onOpenReminderSettings,
  });

  final VoidCallback onOpenAccount;
  final VoidCallback onOpenReminderSettings;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

class WebPushSettings extends StatelessWidget {
  const WebPushSettings({super.key, required this.minute, required this.days});

  final int? minute;
  final Set<int> days;

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}
