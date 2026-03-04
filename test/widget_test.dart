// This is a basic Flutter widget test.
//
// To perform an interaction with a widget in your test, use the WidgetTester
// utility in the flutter_test package. For example, you can send tap and scroll
// gestures. You can also use WidgetTester to find child widgets in the widget
// tree, read text, and verify that the values of widget properties are correct.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:newautoalert/front/sign_in_page.dart';

void main() {
  testWidgets('App loads Sign In screen', (WidgetTester tester) async {
    // Build sign-in page inside a minimal app shell
    await tester.pumpWidget(
      const MaterialApp(
        home: SignInPage(),
      ),
    );

  // Expect ID number and password fields are present
  expect(find.byType(TextFormField), findsNWidgets(2));
  expect(find.text('ID Number'), findsOneWidget);
  expect(find.text('Password'), findsOneWidget);

    // Expect Sign In button exists
    expect(find.text('Sign In'), findsOneWidget);
  });
}
