import 'package:auracinema_mobile/widgets/aura_blue_logo.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('AuraBlueLogo draws without errors', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: Scaffold(body: Center(child: AuraBlueLogo(size: 46)))),
    );

    expect(find.byType(AuraBlueLogo), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
