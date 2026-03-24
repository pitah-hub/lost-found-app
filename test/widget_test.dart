import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:find_it/app/app.dart';

void main() {
  testWidgets('loads dashboard shell', (WidgetTester tester) async {
    await tester.pumpWidget(const ProviderScope(child: LostFoundApp(firebaseReady: false)));
    await tester.pump();
    expect(find.text('Authentication setup error. Check Firebase configuration files.'), findsOneWidget);
  });
}

