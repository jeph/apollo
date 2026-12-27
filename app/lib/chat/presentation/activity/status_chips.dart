import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:material_ui/material_ui.dart';

const _emojiPresentation = '\uFE0F';
const _wordJoiner = '\u2060';
final _leadingEmoji = RegExp(r'^\p{Extended_Pictographic}', unicode: true);
final _commandSlash = RegExp(r'(?<=^|\s)/(?=\w)');

/// What Hermes says about itself while it works, such as that it recalled
/// memories or switched to another model.
class const StatusChips(final List<String> statuses, {super.key})
    extends StatelessWidget {
  @override
  Widget build(BuildContext context) => SelectionContainer.disabled(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 6,
      children: [for (final status in statuses) _StatusChip(status)],
    ),
  );
}

class const _StatusChip(final String status) extends StatelessWidget {
  static const double _lineHeight = 18;
  static const double _fontSize = 13;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final (:emoji, :text) = _splitEmoji(status);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.raise,
        borderRadius: const BorderRadius.all(Radius.circular(16)),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 7, 14, 7),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 8,
          children: [
            ExcludeSemantics(
              child: SizedBox.square(
                dimension: MediaQuery.textScalerOf(context).scale(_lineHeight),
                child: Center(
                  child: emoji == null
                      ? Icon(
                          Icons.info_outline_rounded,
                          size: 15,
                          color: colors.ink3,
                        )
                      : Text(
                          emoji,
                          style: const TextStyle(
                            fontSize: _fontSize,
                            height: 1,
                          ),
                        ),
                ),
              ),
            ),
            Expanded(
              child: Text(
                text.replaceAll(_commandSlash, '/$_wordJoiner'),
                style: ApolloTypography.caption(colors).copyWith(
                  fontSize: _fontSize,
                  height: _lineHeight / _fontSize,
                  fontWeight: FontWeight.w400,
                  color: colors.ink2,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

({String? emoji, String text}) _splitEmoji(String status) {
  final first = status.characters.firstOrNull ?? '';
  final rest = status.substring(first.length).trimLeft();
  if (rest.isEmpty || !_leadingEmoji.hasMatch(first)) {
    return (emoji: null, text: status);
  }
  // Without it, "⚠" shows as a plain symbol instead of an emoji.
  final emoji = first.runes.length == 1 ? '$first$_emojiPresentation' : first;
  return (emoji: emoji, text: rest);
}
