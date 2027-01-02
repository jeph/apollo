import 'package:apollo/agent/domain/agent_name.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_logo.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/shared/text_field_semantics.dart';
import 'package:material_ui/material_ui.dart';

const _charactersLeftWhenCounted = 8;
const _minHeightWithHeader = 400.0;

class const AgentNameDialog({required final String initialName, super.key})
    extends StatefulWidget {
  @override
  State<AgentNameDialog> createState() => _AgentNameDialogState();
}

class _AgentNameDialogState() extends State<AgentNameDialog> {
  late final _name = TextEditingController(text: widget.initialName);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop(_name.text);

  @override
  Widget build(BuildContext context) {
    final visibleHeight =
        MediaQuery.sizeOf(context).height -
        MediaQuery.viewInsetsOf(context).bottom;
    final hasRoomForHeader = visibleHeight >= _minHeightWithHeader;
    return Dialog(
      insetPadding: const EdgeInsets.all(24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasRoomForHeader) const _Header(),
              _NameField(controller: _name, onSubmitted: _save),
              const SizedBox(height: 16),
              Row(
                spacing: 10,
                children: [
                  Expanded(
                    child: ApolloButton(
                      label: 'Cancel',
                      variant: ApolloButtonVariant.soft,
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ),
                  Expanded(
                    child: ApolloButton(label: 'Save', onPressed: _save),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class const _Header() extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.only(top: 8, bottom: 22),
      child: Column(
        children: [
          const ApolloLogo(size: 64),
          const SizedBox(height: 16),
          Semantics(
            header: true,
            child: Text(
              'Name your agent',
              textAlign: TextAlign.center,
              style: ApolloTypography.title(colors),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Used by the assistant and in Live',
            textAlign: TextAlign.center,
            style: ApolloTypography.message(colors)
                .copyWith(color: colors.ink2),
          ),
        ],
      ),
    );
  }
}

class const _NameField({
  required final TextEditingController controller,
  required final VoidCallback onSubmitted,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final style = ApolloTypography.title(colors);
    return TextFieldSemantics(
      child: TextField(
        controller: controller,
        autofocus: true,
        maxLength: maxAgentNameLength,
        buildCounter:
            (_, {required currentLength, required isFocused, maxLength}) =>
                currentLength < maxAgentNameLength - _charactersLeftWhenCounted
                ? null
                : Text(
                    '$currentLength/$maxAgentNameLength',
                    style: ApolloTypography.caption(colors),
                  ),
        textAlign: TextAlign.center,
        textCapitalization: TextCapitalization.words,
        textInputAction: TextInputAction.done,
        onSubmitted: (_) => onSubmitted(),
        style: style,
        cursorColor: colors.accent,
        decoration: InputDecoration(
          hintText: defaultAgentName,
          hintStyle: style.copyWith(color: colors.ink3),
        ),
      ),
    );
  }
}
