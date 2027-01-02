import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/assistant_system.dart';
import 'package:apollo/live/domain/call_kind.dart';
import 'package:material_ui/material_ui.dart';

/// Says once, before the first call, where the user's voice and screen go.
class const LiveIntroduction({
  required final CallKind kind,
  required final AssistantSystem system,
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
                      child: Text(switch (kind) {
                        CallKind.live => 'Talk live with ${context.agentName}',
                        CallKind.pilot => 'Let Pilot use this ${system.device}',
                      }, style: ApolloTypography.title(context.apolloColors)),
                    ),
                  ),
                  const SizedBox(height: 14),
                  _Point(
                    icon: Icons.graphic_eq_rounded,
                    text: switch (kind) {
                      CallKind.live =>
                        'Your voice goes from this ${system.device} straight '
                            'to OpenAI, on your ChatGPT plan. In an open chat, '
                            'its latest messages go there too.',
                      CallKind.pilot =>
                        'Your voice and everything on your screen go from this '
                            '${system.device} straight to OpenAI, on your '
                            'ChatGPT plan. In an open chat, its latest '
                            'messages go there too.',
                    },
                  ),
                  const _Point(
                    icon: Icons.check_circle_outline_rounded,
                    text: 'Real work still goes to your own Hermes.',
                  ),
                  switch (kind) {
                    CallKind.live => const _Point(
                      icon: Icons.center_focus_weak_rounded,
                      text:
                          'Ask about your screen and Hermes takes one picture '
                          'of it.',
                    ),
                    CallKind.pilot => _Point(
                      icon: Icons.touch_app_rounded,
                      text:
                          'Pilot ${system.pointing} and types by itself until '
                          'you stop it.',
                    ),
                  },
                  if (system.screenAccess case final access?
                      when kind == CallKind.pilot)
                    _Point(
                      icon: Icons.screen_share_outlined,
                      text: access.question,
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 4),
          ApolloButton(label: 'Start ${kind.label}', onPressed: onStart),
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
