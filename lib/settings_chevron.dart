// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Reserve the same trailing column in all Settings headers, whether the
/// row opens another screen or expands in place.
const settingsHeaderPadding = EdgeInsets.symmetric(horizontal: 14);

class SettingsChevron extends StatelessWidget {
  const SettingsChevron.expand({super.key}) : expands = true;
  const SettingsChevron.navigate({super.key}) : expands = false;

  final bool expands;

  @override
  Widget build(BuildContext context) {
    final controller = expands ? ExpansibleController.maybeOf(context) : null;
    return ExcludeSemantics(
      child: SizedBox(
        width: 32,
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          widthFactor: 1,
          child: controller == null
              ? Icon(expands ? Icons.expand_more : Icons.chevron_right_rounded)
              : ListenableBuilder(
                  listenable: controller,
                  child: const Icon(Icons.expand_more),
                  builder: (context, child) => AnimatedRotation(
                    turns: controller.isExpanded ? .5 : 0,
                    duration: MediaQuery.disableAnimationsOf(context)
                        ? Duration.zero
                        : const Duration(milliseconds: 200),
                    child: child,
                  ),
                ),
        ),
      ),
    );
  }
}
