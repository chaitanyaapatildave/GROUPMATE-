import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:groupmate_plus/app/app.dart';
import 'package:groupmate_plus/app/app_routes.dart';
import 'package:groupmate_plus/app/router.dart';
import 'package:groupmate_plus/features/onboarding/presentation/splash_screen.dart';

/// Pumps the app, optionally starting at [location].
Future<GoRouter> pumpApp(WidgetTester tester, {String? location}) async {
  final container = ProviderContainer();
  addTearDown(container.dispose);
  await tester.pumpWidget(
    UncontrolledProviderScope(
      container: container,
      child: const GroupmateApp(),
    ),
  );
  final router = container.read(routerProvider);
  if (location != null) {
    router.go(location);
  }
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('splash shows the brand, then opens the welcome screen', (
    tester,
  ) async {
    await tester.pumpWidget(const ProviderScope(child: GroupmateApp()));
    await tester.pump();
    expect(find.byType(SplashScreen), findsOneWidget);
    expect(
      find.text('Plan Together. Manage Together. Settle Smart.'),
      findsOneWidget,
    );

    await tester.pump(SplashScreen.displayDuration);
    await tester.pumpAndSettle();
    expect(find.text('Split expenses fairly'), findsOneWidget);
  });

  testWidgets('welcome pages advance and end at sign-up', (tester) async {
    await pumpApp(tester, location: AppRoutes.welcome);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Settle up with UPI'), findsOneWidget);

    await tester.tap(find.text('Next'));
    await tester.pumpAndSettle();
    expect(find.text('Plan together'), findsOneWidget);

    await tester.tap(find.text('Get started'));
    await tester.pumpAndSettle();
    expect(find.text('Create your account'), findsOneWidget);
  });

  testWidgets('welcome links to sign-in', (tester) async {
    await pumpApp(tester, location: AppRoutes.welcome);
    await tester.tap(find.text('I already have an account'));
    await tester.pumpAndSettle();
    expect(find.text('Welcome back'), findsOneWidget);
  });

  group('login', () {
    testWidgets('validates email before submitting', (tester) async {
      await pumpApp(tester, location: AppRoutes.login);

      final submit = find.text('Email me a sign-in link');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Enter your email address'), findsOneWidget);

      await tester.enterText(
        find.byKey(const ValueKey('auth-email')),
        'not-an-email',
      );
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid email address'), findsOneWidget);
    });

    testWidgets('valid email says sign-in is not connected yet', (
      tester,
    ) async {
      await pumpApp(tester, location: AppRoutes.login);

      await tester.enterText(
        find.byKey(const ValueKey('auth-email')),
        'asha@example.com',
      );
      final submit = find.text('Email me a sign-in link');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pump();
      expect(
        find.text("Sign-in isn't available in this preview build yet."),
        findsOneWidget,
      );
    });

    testWidgets('phone tab shows +91 and validates Indian numbers', (
      tester,
    ) async {
      await pumpApp(tester, location: AppRoutes.login);

      await tester.tap(find.text('Phone'));
      await tester.pumpAndSettle();
      expect(find.text('+91  '), findsOneWidget);

      await tester.enterText(find.byKey(const ValueKey('auth-phone')), '12345');
      final submit = find.text('Send OTP');
      await tester.ensureVisible(submit);
      await tester.tap(submit);
      await tester.pumpAndSettle();
      expect(
        find.text('Enter a valid 10-digit Indian mobile number'),
        findsOneWidget,
      );
    });

    testWidgets('has no password field', (tester) async {
      await pumpApp(tester, location: AppRoutes.login);
      expect(find.textContaining('Password'), findsNothing);
    });
  });

  testWidgets('sign-up requires a name', (tester) async {
    await pumpApp(tester, location: AppRoutes.signUp);

    await tester.enterText(
      find.byKey(const ValueKey('auth-email')),
      'asha@example.com',
    );
    final submit = find.text('Email me a sign-in link');
    await tester.ensureVisible(submit);
    await tester.tap(submit);
    await tester.pumpAndSettle();
    expect(find.text('Enter your name'), findsOneWidget);
  });

  group('home dashboard (debug preview)', () {
    testWidgets('shows empty states, not invented data', (tester) async {
      await pumpApp(tester, location: AppRoutes.home);

      expect(find.text('No balances yet'), findsOneWidget);
      expect(find.text('Quick actions'), findsOneWidget);
      expect(find.text('Create group'), findsOneWidget);
      expect(find.textContaining('₹'), findsNothing);

      await tester.scrollUntilVisible(find.text('Recent activity'), 200);
      expect(find.text('No groups yet'), findsOneWidget);
    });

    testWidgets('bottom navigation switches tabs', (tester) async {
      await pumpApp(tester, location: AppRoutes.home);

      await tester.tap(find.text('Activity'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing here yet'), findsOneWidget);

      await tester.tap(find.text('Account'));
      await tester.pumpAndSettle();
      expect(find.text('Not signed in'), findsOneWidget);
    });

    testWidgets('uses a navigation rail on wide screens', (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await pumpApp(tester, location: AppRoutes.home);
      expect(find.byType(NavigationRail), findsOneWidget);
      expect(find.byType(NavigationBar), findsNothing);
    });
  });
}
