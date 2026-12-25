import 'package:apollo/agent/domain/agent_name_repository.dart';
import 'package:apollo/agent/presentation/agent_name_controller.dart';
import 'package:apollo/agent/presentation/agent_name_entry.dart';
import 'package:apollo/agent/presentation/agent_name_scope.dart';
import 'package:apollo/appearance/presentation/apollo_theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

final class _MemoryAgentNameRepository implements AgentNameRepository {
  new(this.stored);

  String? stored;

  @override
  Future<String?> load() async => stored;

  @override
  Future<void> save(String? name) async => stored = name;
}

void main() {
  group('AgentNameEntry', () {
    Future<_MemoryAgentNameRepository> pump(
      WidgetTester tester, {
      String? stored,
    }) async {
      final repository = _MemoryAgentNameRepository(stored);
      final agent = AgentNameController(repository);
      addTearDown(agent.dispose);
      await agent.load();
      await tester.pumpWidget(
        AgentNameScope(
          notifier: agent,
          child: MaterialApp(
            theme: ApolloTheme.light(),
            home: Scaffold(
              body: Column(
                children: [
                  const AgentNameEntry(),
                  Builder(
                    builder: (context) => Text('Ask ${context.agentName}'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      return repository;
    }

    Future<void> enter(WidgetTester tester, String name, String button) async {
      await tester.tap(find.text('Agent name'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), name);
      await tester.tap(find.text(button));
      await tester.pumpAndSettle();
    }

    testWidgets('should use a new name everywhere at once', (tester) async {
      final repository = await pump(tester);
      expect(find.text('Ask Apollo'), findsOneWidget);

      await enter(tester, ' Jarvis ', 'Save');

      expect(find.text('Jarvis'), findsOneWidget);
      expect(find.text('Ask Jarvis'), findsOneWidget);
      expect(repository.stored, 'Jarvis');
    });

    testWidgets('should go back to Apollo for an empty name', (tester) async {
      final repository = await pump(tester, stored: 'Jarvis');
      expect(find.text('Ask Jarvis'), findsOneWidget);

      await enter(tester, '', 'Save');

      expect(find.text('Ask Apollo'), findsOneWidget);
      expect(repository.stored, isNull);
    });

    testWidgets('should keep the field above a keyboard in landscape', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(914, 411)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await pump(tester);
      await tester.tap(find.text('Agent name'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Parasect');

      tester.view.viewInsets = const FakeViewPadding(bottom: 250);
      await tester.pumpAndSettle();

      expect(find.text('Parasect').hitTestable(), findsOneWidget);
      expect(tester.getRect(find.byType(TextField)).bottom, lessThan(161));
    });

    testWidgets('should keep the name when cancelled', (tester) async {
      final repository = await pump(tester, stored: 'Jarvis');

      await enter(tester, 'Parasect', 'Cancel');

      expect(find.text('Ask Jarvis'), findsOneWidget);
      expect(repository.stored, 'Jarvis');
    });
  });
}
