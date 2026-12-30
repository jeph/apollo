import 'dart:async';

import 'package:apollo/appearance/presentation/apollo_choice_page.dart';
import 'package:apollo/appearance/presentation/apollo_choice_saver.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_radii.dart';
import 'package:apollo/appearance/presentation/apollo_search_field.dart';
import 'package:apollo/appearance/presentation/apollo_setting_row.dart';
import 'package:apollo/appearance/presentation/apollo_settings_page.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:apollo/assistant/domain/birthday.dart';
import 'package:apollo/assistant/domain/pip_hat.dart';
import 'package:apollo/assistant/domain/pip_hat_rotation.dart';
import 'package:apollo/assistant/presentation/birthday_dialog.dart';
import 'package:apollo/chat/domain/message_search.dart';
import 'package:apollo/shared/wording.dart';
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
  PipHat.headphones => 'Headphones',
  PipHat.earmuffs => 'Earmuffs',
  PipHat.visor => 'Visor',
  PipHat.boater => 'Straw boater',
  PipHat.newsboy => 'Newsboy cap',
  PipHat.bike => 'Bike helmet',
  PipHat.tiara => 'Tiara',
  PipHat.bow => 'Big bow',
  PipHat.sombrero => 'Sombrero',
  PipHat.firefighter => 'Firefighter’s helmet',
  PipHat.aviator => 'Pilot’s cap',
  PipHat.diver => 'Diving helmet',
  PipHat.knight => 'Knight’s helmet',
  PipHat.spartan => 'Spartan helmet',
  PipHat.devil => 'Devil horns',
  PipHat.alien => 'Alien antennae',
  PipHat.cat => 'Cat ears',
  PipHat.bear => 'Bear ears',
  PipHat.frog => 'Frog hat',
  PipHat.dinosaur => 'Dinosaur hat',
  PipHat.unicorn => 'Unicorn horn',
  PipHat.sprout => 'Sprout',
  PipHat.strawberry => 'Strawberry',
  PipHat.pineapple => 'Pineapple',
  PipHat.donut => 'Donut',
  PipHat.antlers => 'Reindeer antlers',
  PipHat.pumpkin => 'Pumpkin',
  PipHat.cake => 'Birthday cake',
  PipHat.leprechaun => 'Leprechaun hat',
  PipHat.eggshell => 'Eggshell',
  PipHat.newyear => 'New Year’s hat',
  PipHat.hearts => 'Heart headband',
  PipHat.lincoln => 'Lincoln’s hat',
  PipHat.poppies => 'Poppy crown',
  PipHat.juneteenth => 'Juneteenth cap',
  PipHat.unclesam => 'Uncle Sam hat',
  PipHat.witch => 'Witch hat',
  PipHat.garrison => 'Garrison cap',
  PipHat.turkey => 'Turkey hat',
};

const Map<String, List<PipHat>> _groups = {
  'Everyday': [
    PipHat.beanie,
    PipHat.cap,
    PipHat.bucket,
    PipHat.beret,
    PipHat.trapper,
    PipHat.sunhat,
    PipHat.headphones,
    PipHat.earmuffs,
    PipHat.visor,
    PipHat.boater,
    PipHat.newsboy,
    PipHat.bike,
  ],
  'Dressed up': [
    PipHat.tophat,
    PipHat.bowler,
    PipHat.fedora,
    PipHat.fez,
    PipHat.graduation,
    PipHat.crown,
    PipHat.tiara,
    PipHat.bow,
    PipHat.sombrero,
  ],
  'On the job': [
    PipHat.chef,
    PipHat.hardhat,
    PipHat.captain,
    PipHat.cowboy,
    PipHat.detective,
    PipHat.space,
    PipHat.firefighter,
    PipHat.aviator,
    PipHat.diver,
  ],
  'Make-believe': [
    PipHat.wizard,
    PipHat.pirate,
    PipHat.viking,
    PipHat.jester,
    PipHat.halo,
    PipHat.knight,
    PipHat.spartan,
    PipHat.devil,
    PipHat.alien,
  ],
  'Animals': [
    PipHat.cat,
    PipHat.bear,
    PipHat.frog,
    PipHat.dinosaur,
    PipHat.unicorn,
  ],
  'Food and nature': [
    PipHat.mushroom,
    PipHat.flowers,
    PipHat.sprout,
    PipHat.strawberry,
    PipHat.pineapple,
    PipHat.donut,
  ],
  'Parties and play': [
    PipHat.party,
    PipHat.cake,
    PipHat.propeller,
    PipHat.nightcap,
  ],
  'Seasonal': [
    PipHat.newyear,
    PipHat.hearts,
    PipHat.lincoln,
    PipHat.leprechaun,
    PipHat.bunny,
    PipHat.eggshell,
    PipHat.poppies,
    PipHat.juneteenth,
    PipHat.unclesam,
    PipHat.witch,
    PipHat.pumpkin,
    PipHat.garrison,
    PipHat.turkey,
    PipHat.santa,
    PipHat.antlers,
  ],
};

/// What else someone might search for.
String _keywords(PipHat hat) => switch (hat) {
  PipHat.none => 'nothing bare',
  PipHat.beanie => 'winter wool knit bobble pom',
  PipHat.cap => 'baseball sport',
  PipHat.bucket => 'fishing summer',
  PipHat.beret => 'french artist painter',
  PipHat.trapper => 'ushanka winter fur',
  PipHat.sunhat => 'summer beach straw',
  PipHat.tophat => 'gentleman magician formal',
  PipHat.bowler => 'derby',
  PipHat.fedora => 'gangster jazz',
  PipHat.fez => 'tassel',
  PipHat.graduation => 'school university mortarboard student',
  PipHat.crown => 'king queen royal gold',
  PipHat.chef => 'cook kitchen baker',
  PipHat.hardhat => 'builder construction safety labor day holiday',
  PipHat.captain => 'sailor navy ship boat',
  PipHat.cowboy => 'western sheriff',
  PipHat.detective => 'sherlock holmes deerstalker',
  PipHat.space => 'astronaut spaceman nasa',
  PipHat.wizard => 'magic witch halloween',
  PipHat.pirate => 'skull ship halloween',
  PipHat.viking => 'horns norse',
  PipHat.jester => 'joker clown fool',
  PipHat.halo => 'angel',
  PipHat.mushroom => 'toadstool',
  PipHat.party => 'birthday',
  PipHat.santa => 'christmas xmas winter holiday',
  PipHat.nightcap => 'sleep bed',
  PipHat.bunny => 'rabbit easter holiday animals',
  PipHat.propeller => 'beanie helicopter',
  PipHat.flowers => 'spring floral hippie',
  PipHat.headphones => 'music dj',
  PipHat.earmuffs => 'winter fur warm',
  PipHat.visor => 'tennis golf sport summer',
  PipHat.boater => 'summer',
  PipHat.newsboy => 'flat cap peaky',
  PipHat.bike => 'bicycle cycling sport safety',
  PipHat.tiara => 'princess queen royal silver',
  PipHat.bow => 'ribbon',
  PipHat.sombrero => 'mexican mariachi',
  PipHat.firefighter => 'fireman',
  PipHat.aviator => 'aviator goggles plane flying',
  PipHat.diver => 'scuba sea ocean',
  PipHat.knight => 'armor armour medieval',
  PipHat.spartan => 'roman greek gladiator',
  PipHat.devil => 'demon halloween red',
  PipHat.alien => 'space ufo martian bobble',
  PipHat.cat => 'kitty kitten',
  PipHat.bear => 'teddy',
  PipHat.frog => 'toad',
  PipHat.dinosaur => 'dino',
  PipHat.unicorn => 'pony magic horse',
  PipHat.sprout => 'plant leaf seedling',
  PipHat.strawberry => 'fruit berry',
  PipHat.pineapple => 'fruit',
  PipHat.donut => 'doughnut sweet',
  PipHat.antlers => 'christmas xmas deer winter',
  PipHat.pumpkin => 'halloween autumn fall thanksgiving',
  PipHat.cake => 'candles party',
  PipHat.leprechaun => 'irish lucky st patricks day green holiday',
  PipHat.eggshell => 'easter chick',
  PipHat.newyear => 'new years eve party clock gold glitter holiday',
  PipHat.hearts => 'valentines day love holiday',
  PipHat.lincoln => 'abraham presidents day stovepipe beard holiday',
  PipHat.poppies => 'memorial day flower red holiday',
  PipHat.juneteenth => 'freedom day flag star holiday',
  PipHat.unclesam =>
    'independence day fourth 4th of july usa american flag holiday',
  PipHat.witch => 'halloween magic holiday',
  PipHat.garrison => 'veterans day army soldier military holiday',
  PipHat.turkey => 'thanksgiving bird feathers holiday',
};

final class _HatSearch(String query) {
  final _words = WordQuery(query);

  bool get isEmpty => _words.terms.isEmpty;

  bool finds(PipHat hat, {String group = ''}) {
    if (isEmpty) return true;
    final name = pipHatName(hat);
    final whole = name.replaceAll('’', '');
    return _words.matches('$name $whole $group hat ${_keywords(hat)}');
  }
}

const _failure = 'Couldn’t save this hat. Try again.';

String _period(Duration time) => switch (time) {
  Duration.zero => 'time you use the assistant',
  Duration(inDays: 7) => 'week',
  Duration(inDays: 1) => 'day',
  Duration(inHours: 1) => 'hour',
  Duration(inHours: > 1) => counted(time.inHours, 'hour'),
  _ => counted(time.inMinutes, 'minute'),
};

String describePipHat(PipHat hat, PipHatRotation rotation) =>
    switch (rotation.every) {
      null => pipHatName(hat),
      final every => 'Random, every ${_period(every)}',
    };

class const PipHatPage({
  required final PipHat hat,
  required final PipHatRotation rotation,
  required final Future<void> Function(PipHat hat) onHatSelected,

  /// Returns the hat that Pip wears by then.
  required final Future<PipHat> Function(PipHatRotation rotation)
  onRotationChanged,
  required final bool holidayOverride,
  required final Future<void> Function({required bool overrides})
  onHolidayOverrideChanged,
  required final Birthday? birthday,
  required final Future<void> Function(Birthday? birthday) onBirthdayChanged,
  super.key,
}) extends StatefulWidget {
  @override
  State<PipHatPage> createState() => _PipHatPageState();
}

class _PipHatPageState() extends State<PipHatPage> {
  final _query = TextEditingController();
  late PipHat _hat = widget.hat;
  late PipHatRotation _rotation = widget.rotation;
  late PipHatRotation _saved = widget.rotation;

  late bool _holidayOverride = widget.holidayOverride;
  var _isHolidayUnsaved = false;

  late Birthday? _birthday = widget.birthday;
  var _isBirthdayUnsaved = false;

  /// The tile that couldn't be saved, or none of them for all hats at once.
  ({PipHat? tile})? _unsaved;

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _saveInterval(Duration? every) async {
    final rotation = (every: every, leftOut: _rotation.leftOut);
    final hat = await widget.onRotationChanged(rotation);
    if (!mounted) return;
    setState(() {
      _rotation = _saved = rotation;
      _hat = hat;
      _unsaved = null;
    });
  }

  Future<void> _leaveOut(Set<PipHat> hats, {PipHat? tile}) async {
    final rotation = (every: _rotation.every, leftOut: hats);
    setState(() {
      _rotation = rotation;
      _unsaved = null;
    });
    try {
      await widget.onRotationChanged(rotation);
      _saved = rotation;
    } on Exception {
      final isOutdated = !identical(_rotation.leftOut, hats);
      if (!mounted || isOutdated) return;
      setState(() {
        _rotation = _saved;
        _unsaved = (tile: tile);
      });
    }
  }

  Future<void> _toggleHolidayOverride() async {
    final overrides = !_holidayOverride;
    setState(() {
      _holidayOverride = overrides;
      _isHolidayUnsaved = false;
    });
    try {
      await widget.onHolidayOverrideChanged(overrides: overrides);
    } on Exception {
      final isOutdated = _holidayOverride != overrides;
      if (!mounted || isOutdated) return;
      setState(() {
        _holidayOverride = !overrides;
        _isHolidayUnsaved = true;
      });
    }
  }

  Future<void> _chooseBirthday() async {
    final choice = await showDialog<BirthdayChoice>(
      context: context,
      builder: (_) => BirthdayDialog(birthday: _birthday),
    );
    if (choice == null || !mounted) return;
    var hasFailed = false;
    try {
      await widget.onBirthdayChanged(choice.birthday);
    } on Exception {
      hasFailed = true;
    }
    if (!mounted) return;
    setState(() {
      _isBirthdayUnsaved = hasFailed;
      if (!hasFailed) _birthday = choice.birthday;
    });
  }

  void _toggle(PipHat hat) {
    final leftOut = {..._rotation.leftOut};
    if (!leftOut.remove(hat)) leftOut.add(hat);
    unawaited(_leaveOut(leftOut, tile: hat));
  }

  Future<void> _chooseInterval() => Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (_) => ApolloChoicePage<Duration?>(
        title: 'Change hats',
        choices: [
          (
            value: null,
            title: 'Never',
            description: 'Pip wears the hat you choose',
            picture: null,
          ),
          for (final every in pipHatIntervals)
            (
              value: every,
              title: 'Every ${_period(every)}',
              description: null,
              picture: null,
            ),
        ],
        selected: _rotation.every,
        onSelected: _saveInterval,
        failure: 'Couldn’t save this setting. Try again.',
        note:
            'Pip puts on a random hat, and never the same one twice in a row. '
            'If you can’t see Pip when it is time, it changes hats the next '
            'time you do.',
      ),
    ),
  );

  @override
  Widget build(BuildContext context) => ApolloSettingsScaffold(
    title: 'Pip’s hat',
    body: Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
          child: ApolloSearchField(controller: _query, hint: 'Search hats'),
        ),
        Expanded(
          child: ListenableBuilder(
            listenable: _query,
            builder: (context, _) =>
                _rotation.every == null ? _buildChoice() : _buildRotation(),
          ),
        ),
      ],
    ),
  );

  Widget _buildChoice() => ApolloChoiceSaver(
    selected: _hat,
    onSelected: widget.onHatSelected,
    builder:
        (context, {required isSelected, required hasFailed, required choose}) =>
            _HatList(
              query: _query.text,
              settings: [_intervalRow('Never'), _holidayRow(), _birthdayRow()],
              buildNone: () => ApolloChoiceRow(
                choice: (
                  value: PipHat.none,
                  title: pipHatName(PipHat.none),
                  description: 'Uses the least battery',
                  picture: const _HatPicture(
                    'assets/bubbles/pip.png',
                    size: 60,
                  ),
                ),
                selected: isSelected(PipHat.none),
                failure: hasFailed(PipHat.none) ? _failure : null,
                onTap: () => choose(PipHat.none),
              ),
              buildTile: (hat) => _HatTile(
                hat: hat,
                look: isSelected(hat) ? _TileLook.worn : _TileLook.plain,
                failure: hasFailed(hat) ? _failure : null,
                onTap: () => choose(hat),
              ),
            ),
  );

  Widget _buildRotation() {
    final leftOut = _rotation.leftOut;
    final picked = allPipHats.length - leftOut.length;
    return _HatList(
      query: _query.text,
      settings: [
        _intervalRow('Every ${_period(_rotation.every!)}'),
        _holidayRow(),
        _birthdayRow(),
        ApolloSettingRow(
          icon: Icons.shuffle_rounded,
          title: picked == 0
              ? 'No hats to pick from'
              : '$picked of ${counted(allPipHats.length, 'hat')}',
          description: picked == 0
              ? 'Pip keeps the hat it has on. Tap hats to add them.'
              : 'Tap a hat to leave it out or add it again',
          error: _unsaved == (tile: null)
              ? 'Couldn’t save your hats. Try again.'
              : null,
          action: leftOut.isEmpty
              ? (label: 'Clear', onPressed: () => _leaveOut(allPipHats))
              : (label: 'Use all', onPressed: () => _leaveOut(const {})),
        ),
      ],
      buildTile: (hat) => _HatTile(
        hat: hat,
        look: leftOut.contains(hat) ? _TileLook.leftOut : _TileLook.picked,
        failure: _unsaved == (tile: hat) ? _failure : null,
        onTap: () => _toggle(hat),
      ),
    );
  }

  Widget _intervalRow(String description) => ApolloSettingRow(
    icon: Icons.schedule_rounded,
    title: 'Change hats',
    description: description,
    onTap: _chooseInterval,
    trailing: Icon(
      Icons.chevron_right_rounded,
      color: context.apolloColors.ink2,
    ),
  );

  Widget _holidayRow() => ApolloSettingRow(
    icon: Icons.celebration_outlined,
    title: 'Holiday override',
    description:
        'On US holidays, Pip wears a matching hat instead, such as the Santa '
        'hat on December 24 and 25',
    error: _isHolidayUnsaved ? 'Couldn’t save this setting. Try again.' : null,
    onTap: _toggleHolidayOverride,
    trailing: ApolloSwitch(
      value: _holidayOverride,
      onChanged: (_) => _toggleHolidayOverride(),
    ),
  );

  Widget _birthdayRow() => ApolloSettingRow(
    icon: Icons.cake_outlined,
    title: 'Birthday override',
    description: switch (_birthday) {
      null => 'Wear a birthday cake on your birthday',
      final birthday => 'Wear a birthday cake on ${describeBirthday(birthday)}',
    },
    error: _isBirthdayUnsaved
        ? 'Couldn’t save your birthday. Try again.'
        : null,
    onTap: _chooseBirthday,
    trailing: Icon(
      Icons.edit_outlined,
      size: 20,
      color: context.apolloColors.ink2,
    ),
  );
}

/// Every row is a child of its own, so only pictures close to the screen load.
class const _HatList({
  required final String query,
  required final List<Widget> settings,
  required final Widget Function(PipHat hat) buildTile,
  final Widget Function()? buildNone,
}) extends StatelessWidget {
  static const _gap = 8.0;
  static const _leastTileWidth = 100.0;
  static final EdgeInsets _padding = ApolloSettingsPage.padding.copyWith(
    top: 10,
  );

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = constraints.maxWidth - _padding.horizontal;
      // Most groups fill rows of three.
      final columns = switch ((width + _gap) ~/ (_leastTileWidth + _gap)) {
        >= 6 => 6,
        >= 3 => 3,
        _ => 2,
      };
      final search = _HatSearch(query);
      final rows = [
        if (buildNone case final buildNone? when search.finds(PipHat.none))
          ApolloGroupedCard(rows: [buildNone()]),
        for (final MapEntry(key: group, value: hats) in _groups.entries)
          ..._groupRows(group, [
            for (final hat in hats)
              if (search.finds(hat, group: group)) hat,
          ], columns),
      ];
      return ListView(
        key: ValueKey(query),
        padding: _padding,
        keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
        children: [
          if (search.isEmpty)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: ApolloGroupedCard(rows: settings),
            ),
          ...rows,
          if (rows.isEmpty)
            ApolloSettingsNote('No hats match “${query.trim()}”.'),
          if (search.isEmpty)
            const ApolloSettingsNote(
              'Pip wears it wherever you see it. A hat uses a little more '
              'battery, mostly while you move Pip.',
            ),
        ],
      );
    },
  );

  Iterable<Widget> _groupRows(
    String group,
    List<PipHat> hats,
    int columns,
  ) sync* {
    if (hats.isEmpty) return;
    yield _GroupTitle(group);
    for (var first = 0; first < hats.length; first += columns) {
      yield Padding(
        padding: const EdgeInsets.only(bottom: _gap),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: _gap,
          children: [
            for (var at = first; at < first + columns; at++)
              Expanded(
                child: at < hats.length
                    ? buildTile(hats[at])
                    : const SizedBox.shrink(),
              ),
          ],
        ),
      );
    }
  }
}

class const _GroupTitle(final String title) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
      child: Semantics(
        header: true,
        child: Text(
          title,
          style: ApolloTypography.caption(colors).copyWith(color: colors.ink2),
        ),
      ),
    );
  }
}

/// Keeps its place while it loads, so nothing on the page moves.
class const _HatPicture(
  final String asset, {
  required final double size,
  final double opacity = 1,
}) extends StatelessWidget {
  static const _appearing = Duration(milliseconds: 120);

  @override
  Widget build(BuildContext context) => Image.asset(
    asset,
    width: size,
    height: size,
    excludeFromSemantics: true,
    opacity: AlwaysStoppedAnimation(opacity),
    frameBuilder: (context, child, frame, wasLoaded) => wasLoaded
        ? child
        : AnimatedOpacity(
            opacity: frame == null ? 0 : 1,
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : _appearing,
            child: child,
          ),
  );
}

enum _TileLook { plain, worn, picked, leftOut }

class const _HatTile({
  required final PipHat hat,
  required final _TileLook look,
  required final String? failure,
  required final VoidCallback onTap,
}) extends StatelessWidget {
  IconData? get _badge => switch (look) {
    _TileLook.plain || _TileLook.worn => null,
    _TileLook.picked => Icons.check_circle_rounded,
    _TileLook.leftOut => Icons.radio_button_unchecked_rounded,
  };

  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final isLeftOut = look == _TileLook.leftOut;
    return MergeSemantics(
      child: Semantics(
        inMutuallyExclusiveGroup: _badge == null,
        checked: look == _TileLook.worn || look == _TileLook.picked,
        child: Material(
          color: colors.sunk,
          shape: RoundedRectangleBorder(
            borderRadius: ApolloRadii.cardBorder,
            side: BorderSide(
              color: look == _TileLook.worn
                  ? colors.accent
                  : Colors.transparent,
              width: 2,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: ApolloInkWell(
            onTap: onTap,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                _HatTileContent(
                  hat: hat,
                  isLeftOut: isLeftOut,
                  failure: failure,
                ),
                if (_badge case final badge?)
                  PositionedDirectional(
                    top: 6,
                    end: 6,
                    child: Icon(
                      badge,
                      size: 20,
                      color: isLeftOut ? colors.ink2 : colors.accent,
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class const _HatTileContent({
  required final PipHat hat,
  required final bool isLeftOut,
  required final String? failure,
}) extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    final colors = context.apolloColors;
    final caption = ApolloTypography.caption(colors);
    return Padding(
      padding: const EdgeInsets.fromLTRB(6, 8, 6, 10),
      child: Column(
        spacing: 4,
        children: [
          _HatPicture(
            'assets/bubbles/hats/${hat.name}.webp',
            size: 88,
            opacity: isLeftOut ? 0.35 : 1,
          ),
          Text(
            pipHatName(hat),
            textAlign: TextAlign.center,
            style: caption.copyWith(
              color: isLeftOut ? colors.ink2 : colors.ink,
            ),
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
    );
  }
}
