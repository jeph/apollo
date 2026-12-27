import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

/// Says once, before the first call, where the user's voice and screen go.
class const LiveIntroduction({
  required final VoidCallback onStart,
  required final VoidCallback onDecline,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              primary: false,
              padding: const EdgeInsets.only(top: 20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Semantics(
                      header: true,
                      liveRegion: true,
                      child: Text(
                        'Talk live with ${context.agentName}',
                        style: ApolloTypography.title(context.apolloColors),
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  const _Point(
                    icon: Icons.graphic_eq_rounded,
                    text:
                        'Your voice goes from this phone straight to OpenAI, '
                        'on your ChatGPT plan. In an open chat, its latest '
                        'messages go there too.',
                  ),
                  const _Point(
                    icon: Icons.present_to_all_rounded,
                    text:
                        'Share your screen or just one app, and OpenAI gets a '
                        'picture whenever it changes.',
                  ),
                  const _Point(
                    icon: Icons.check_circle_outline_rounded,
                    text: 'Real work still goes to your own Hermes.',
                  ),
                  const _Point(
                    icon: Icons.center_focus_weak_rounded,
                    text:
                        'Ask about your screen and Hermes takes one picture '
                        'of it.',
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          ApolloButton(label: 'Start Live', onPressed: onStart),
          const SizedBox(height: 10),
          ApolloButton(
            label: 'Not now',
            variant: ApolloButtonVariant.soft,
            onPressed: onDecline,
          ),
        ],
      ),
    );
  }
}

class const _Point({required final IconData icon, required final String text})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 14,
        children: [
          Icon(icon, size: 22, color: colors.accent),
          Expanded(child: Text(text, style: ApolloTypography.message(colors))),
        ],
      ),
    );
  }
}
