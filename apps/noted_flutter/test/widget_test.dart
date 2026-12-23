import 'package:flutter_test/flutter_test.dart';
import 'package:noted_core/noted_core.dart';
import 'package:noted_flutter/main.dart';

void main() {
  testWidgets('NotedApp boots and renders workspace title', (
    WidgetTester tester,
  ) async {
    await tester.pumpWidget(
      NotedApp(repository: LocalLibraryRepository.memory()),
    );
    await tester.pumpAndSettle();

    expect(find.text('Noted'), findsWidgets);
  });
}
