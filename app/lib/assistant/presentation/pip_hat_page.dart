import 'package:apollo/appearance/presentation/apollo_choice_page.dart';
import 'package:apollo/appearance/presentation/apollo_choice_saver.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_settings_page.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:material_ui/material_ui.dart';

String pipHatName(PipHat hat) => switch (hat) {
  PipHat.none => 'No hat',
  PipHat.beanie => 'Beanie',
  PipHat.cap => 'Cap',
  PipHat.bucket => 'Bucket hat',
  PipHat.beret => 'Beret',
  PipHat.trapper => 'Trapper hat',
  PipHat.sunhat => 'Sun hat',
  PipHat.tophat => 'Top hat',
  PipHat.bowler => 'Bowler',
  PipHat.fedora => 'Fedora',
  PipHat.fez => 'Fez',
  PipHat.graduation => 'Graduation cap',
  PipHat.crown => 'Crown',
  PipHat.chef => 'Chef’s hat',
  PipHat.hardhat => 'Hard hat',
  PipHat.captain => 'Captain’s cap',
  PipHat.cowboy => 'Cowboy hat',
  PipHat.detective => 'Detective hat',
  PipHat.space => 'Space helmet',
  PipHat.wizard => 'Wizard hat',
  PipHat.pirate => 'Pirate hat',
  PipHat.viking => 'Viking helmet',
  PipHat.jester => 'Jester hat',
  PipHat.halo => 'Halo',
  PipHat.mushroom => 'Mushroom',
  PipHat.party => 'Party hat',
  PipHat.santa => 'Santa hat',
  PipHat.nightcap => 'Nightcap',
  PipHat.bunny => 'Bunny ears',
  PipHat.propeller => 'Propeller cap',
  PipHat.flowers => 'Flower crown',
};

const Map<String, List<PipHat>> _groups = {
  'Everyday': [
    PipHat.beanie,
    PipHat.cap,
    PipHat.bucket,
    PipHat.beret,
    PipHat.trapper,
    PipHat.sunhat,
  ],
  'Dressed up': [
    PipHat.tophat,
    PipHat.bowler,
    PipHat.fedora,
    PipHat.fez,
    PipHat.graduation,
    PipHat.crown,
  ],
  'On the job': [
    PipHat.chef,
    PipHat.hardhat,
    PipHat.captain,
    PipHat.cowboy,
    PipHat.detective,
    PipHat.space,
  ],
  'Make-believe': [
    PipHat.wizard,
    PipHat.pirate,
    PipHat.viking,
    PipHat.jester,
    PipHat.halo,
    PipHat.mushroom,
  ],
  'Parties and seasons': [
    PipHat.party,
    PipHat.santa,
    PipHat.nightcap,
    PipHat.bunny,
    PipHat.propeller,
    PipHat.flowers,
  ],
};

const _failure = 'Couldn’t save this hat. Try again.';

class const PipHatPage({
  required final PipHat selected,
  required final Future<void> Function(PipHat hat) onSelected,
  super.key,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) => ApolloChoiceSaver(
    selected: selected,
    onSelected: onSelected,
    builder:
        (context, {required isSelected, required hasFailed, required choose}) =>
            ApolloSettingsPage(
              title: 'Pip’s hat',
              children: [
                ApolloGroupedCard(
                  rows: [
                    ApolloChoiceRow(
                      choice: (
                        value: PipHat.none,
                        title: pipHatName(PipHat.none),
                        description: 'Uses the least battery',
                        picture: Image.asset(
                          'assets/bubbles/pip.png',
                          width: 60,
                          excludeFromSemantics: true,
                        ),
                      ),
                      selected: isSelected(PipHat.none),
                      failure: hasFailed(PipHat.none) ? _failure : null,
                      onTap: () => choose(PipHat.none),
                    ),
                  ],
                ),
                for (final MapEntry(key: title, value: hats) in _groups.entries)
                  _HatGroup(
                    title: title,
                    tiles: [
                      for (final hat in hats)
                        _HatTile(
                          hat: hat,
                          selected: isSelected(hat),
                          failure: hasFailed(hat) ? _failure : null,
                          onTap: () => choose(hat),
                        ),
                    ],
                  ),
                const ApolloSettingsNote(
                  'Pip wears it wherever you see it. A hat uses a little more '
                  'battery while Pip moves, most of all during Live calls.',
                ),
              ],
            ),
  );
}

class const _HatGroup({
  required final String title,
  required final List<Widget> tiles,
}) extends StatelessWidget {
  static const _gap = 8.0;
  static const _leastTileWidth = 100.0;

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 22, 12, 8),
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: ApolloTypography.caption(colors)
                  .copyWith(color: colors.ink2),
            ),
          ),
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            final width = constraints.maxWidth;
            // Six hats fill whole rows of two, three or six.
            final columns = switch ((width + _gap) ~/
                (_leastTileWidth + _gap)) {
              >= 6 => 6,
              >= 3 => 3,
              _ => 2,
            };
            return Wrap(
              spacing: _gap,
              runSpacing: _gap,
              children: [
                for (final tile in tiles)
                  SizedBox(
                    width: (width - _gap * (columns - 1)) / columns,
                    child: tile,
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

class const _HatTile({
  required final PipHat hat,
  required final bool selected,
  required final String? failure,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final caption = ApolloTypography.caption(colors);
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: true,
        checked: selected,
        child: Material(
          color: colors.sunk,
          shape: RoundedRectangleBorder(
            borderRadius: ApolloRadii.cardBorder,
            side: BorderSide(
              color: selected ? colors.accent : Colors.transparent,
              width: 2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: ApolloInkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
              child: Column(
                spacing: 4,
                children: [
                  Image.asset(
                    'assets/bubbles/hats/${hat.name}.webp',
                    width: 88,
                    excludeFromSemantics: true,
                  ),
                  Text(
                    pipHatName(hat),
                    textAlign: TextAlign.center,
                    style: caption.copyWith(color: colors.ink),
                  ),
                  if (failure case final failure?)
                    Semantics(
                      liveRegion: true,
                      child: Text(
                        failure,
                        textAlign: TextAlign.center,
                        style: caption.copyWith(color: colors.alert),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
