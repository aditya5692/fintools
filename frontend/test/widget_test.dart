import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:lease_saas_frontend/main.dart'; // Using the project name provided to flutter create

void main() {
  testWidgets('App smoke test loads Lease Wizard', (WidgetTester tester) async {
    // Inject the Riverpod ProviderScope and root app widget
    await tester.pumpWidget(const ProviderScope(child: LeaseSaaSApp()));

    // Verify that the title of the Lease Wizard is present somewhere in the router's tree
    expect(find.text('Add New Lease (Ind AS 116)'), findsOneWidget);
  });
}
