import 'package:apollo/appearance/domain/appearance_mode.dart';
import 'package:apollo/appearance/presentation/apollo_colors.dart';
import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:apollo/appearance/presentation/apollo_typography.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  group('ApolloTheme and ApolloColors', () {
    test('should configure Catppuccin Mocha dark tokens with Mauve accent', () {
      final theme = ApolloTheme.dark();

      expect(theme.brightness, equals(Brightness.dark));
      expect(theme.scaffoldBackgroundColor, equals(const Color(0xFF1E1E2E)));
      expect(theme.colorScheme.primary, equals(const Color(0xFFCBA6F7)));
      expect(theme.extension<ApolloColors>(), equals(ApolloColors.mocha));
    });

    test(
      'should configure Catppuccin Latte light tokens with Mauve accent',
      () {
        final theme = ApolloTheme.light();

        expect(theme.brightness, equals(Brightness.light));
        expect(theme.scaffoldBackgroundColor, equals(const Color(0xFFEFF1F5)));
        expect(theme.colorScheme.primary, equals(const Color(0xFF8839EF)));
        expect(theme.extension<ApolloColors>(), equals(ApolloColors.latte));
      },
    );

    test('should wire Plus Jakarta Sans and Geist Mono font families', () {
      final theme = ApolloTheme.dark();

      expect(
        theme.textTheme.bodyLarge?.fontFamily,
        equals(apolloSansFontFamily),
      );
      expect(
        ApolloTypography.mono(ApolloColors.mocha).fontFamily,
        equals(apolloMonoFontFamily),
      );
    });

    test('should interpolate between Mocha and Latte via lerp', () {
      final midpoint = ApolloColors.mocha.lerp(ApolloColors.latte, 0.5);

      expect(
        midpoint.bg,
        equals(Color.lerp(ApolloColors.mocha.bg, ApolloColors.latte.bg, 0.5)),
      );
      expect(
        midpoint.accent,
        equals(
          Color.lerp(ApolloColors.mocha.accent, ApolloColors.latte.accent, 0.5),
        ),
      );
    });

    test('should map AppearanceMode to Flutter ThemeMode', () {
      expect(toFlutterThemeMode(AppearanceMode.auto), equals(ThemeMode.system));
      expect(toFlutterThemeMode(AppearanceMode.light), equals(ThemeMode.light));
      expect(toFlutterThemeMode(AppearanceMode.dark), equals(ThemeMode.dark));
    });
  });

  group('Apollo base controls', () {
    testWidgets(
      'should render ApolloButton, ApolloSwitch, and ApolloRoundIconButton '
      'without overflow at 2x text scale',
      (tester) async {
        var buttonClicks = 0;
        var switchValue = false;
        var iconClicks = 0;

        await tester.pumpWidget(
          MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(2)),
            child: MaterialApp(
              theme: ApolloTheme.dark(),
              home: Scaffold(
                body: ListView(
                  padding: const EdgeInsets.all(20),
                  children: [
                    ApolloButton(
                      label: 'Pair with Hermes',
                      onPressed: () => buttonClicks += 1,
                    ),
                    const SizedBox(height: 12),
                    ApolloButton(
                      label: 'Cancel',
                      variant: ApolloButtonVariant.quiet,
                      onPressed: () {},
                    ),
                    const SizedBox(height: 12),
                    ApolloButton(
                      label: 'Unpair device',
                      variant: ApolloButtonVariant.danger,
                      onPressed: () {},
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        ApolloSwitch(
                          value: switchValue,
                          onChanged: (next) => switchValue = next,
                        ),
                        const SizedBox(width: 12),
                        ApolloRoundIconButton(
                          icon: const Icon(Icons.close),
                          tooltip: 'Close',
                          onPressed: () => iconClicks += 1,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Pair with Hermes'));
        await tester.tap(find.byType(ApolloSwitch));
        await tester.tap(find.byTooltip('Close'));
        await tester.pump();

        expect(buttonClicks, equals(1));
        expect(switchValue, isTrue);
        expect(iconClicks, equals(1));
        expect(tester.takeException(), isNull);
      },
    );
  });
}
