import 'package:apollo/appearance/presentation/apollo_controls.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

bool isSwitchOn(WidgetTester tester, String title) => tester
    .widget<ApolloSwitch>(
      find.descendant(
        of: find.ancestor(
          of: find.text(title),
          matching: find.byType(MergeSemantics),
        ),
        matching: find.byType(ApolloSwitch),
      ),
    )
    .value;
