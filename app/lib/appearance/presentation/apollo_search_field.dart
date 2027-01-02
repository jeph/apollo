import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/shared/text_field_semantics.dart';
import 'package:material_ui/material_ui.dart';

class const ApolloSearchField({
  required final TextEditingController controller,
  required final String hint,
  final FocusNode? focusNode,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final style = ApolloTypography.body(colors);
    return Container(
      height: 46,
      padding: const EdgeInsets.symmetric(horizontal: 16),
      decoration: BoxDecoration(
        color: colors.sunk,
        borderRadius: BorderRadius.circular(23),
      ),
      child: Row(
        children: [
          Icon(Icons.search_rounded, size: 20, color: colors.ink3),
          const SizedBox(width: 10),
          Expanded(
            child: TextFieldSemantics(
              child: TextField(
                controller: controller,
                focusNode: focusNode,
                textInputAction: TextInputAction.search,
                style: style,
                decoration: borderlessInputDecoration(
                  context,
                  hint: hint,
                  style: style,
                ),
              ),
            ),
          ),
          ListenableBuilder(
            listenable: controller,
            builder: (context, _) => controller.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    tooltip: 'Clear search',
                    onPressed: controller.clear,
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints.tightFor(
                      width: 32,
                      height: 32,
                    ),
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: colors.ink3,
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}
