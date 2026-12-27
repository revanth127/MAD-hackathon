import 'package:flutter_test/flutter_test.dart';

import 'package:wardwatch/main.dart';

void main() {
  testWidgets('App builds home page', (WidgetTester tester) async {
    await tester.pumpWidget(const WardWatchApp());
    expect(find.text('WardWatch'), findsWidgets);
    expect(find.text('Report an issue'), findsOneWidget);
  });
}
