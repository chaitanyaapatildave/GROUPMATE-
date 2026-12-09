import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/widgets/brand_mark.dart';
import '../../../core/widgets/responsive_center.dart';
import 'widgets/onboarding_page.dart';
import 'widgets/page_dots.dart';

/// First-run introduction: three short pages, then sign up or sign in.
class WelcomeScreen extends StatefulWidget {
  const WelcomeScreen({super.key});

  @override
  State<WelcomeScreen> createState() => _WelcomeScreenState();
}

class _WelcomeScreenState extends State<WelcomeScreen> {
  static const _pages = [
    OnboardingPageData(
      icon: Icons.receipt_long_rounded,
      secondaryIcon: Icons.currency_rupee_rounded,
      title: 'Split expenses fairly',
      body:
          'Equal, exact, percentage or share-based splits — down to the '
          'last paisa, for trips, flats and family events.',
    ),
    OnboardingPageData(
      icon: Icons.handshake_rounded,
      secondaryIcon: Icons.qr_code_2_rounded,
      title: 'Settle up with UPI',
      body:
          'See who owes whom with the fewest payments. Balances update '
          'only when the person you paid confirms it.',
    ),
    OnboardingPageData(
      icon: Icons.event_available_rounded,
      secondaryIcon: Icons.checklist_rounded,
      title: 'Plan together',
      body:
          'One shared space for your group — friends, roommates, family '
          'or the office team.',
    ),
  ];

  final _controller = PageController();
  int _index = 0;

  bool get _isLast => _index == _pages.length - 1;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _next() {
    if (_isLast) {
      context.go(AppRoutes.signUp);
      return;
    }
    _controller.nextPage(
      duration: AppMotion.medium,
      curve: AppMotion.emphasized,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            ResponsiveCenter(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                AppSpacing.sm,
                AppSpacing.xs,
                0,
              ),
              maxWidth: AppBreakpoints.contentMaxWidth,
              child: Row(
                children: [
                  const BrandLockup(markSize: 32),
                  const Spacer(),
                  AnimatedOpacity(
                    opacity: _isLast ? 0 : 1,
                    duration: AppMotion.short,
                    child: TextButton(
                      onPressed: _isLast
                          ? null
                          : () => _controller.animateToPage(
                              _pages.length - 1,
                              duration: AppMotion.medium,
                              curve: AppMotion.emphasized,
                            ),
                      child: const Text('Skip'),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                controller: _controller,
                itemCount: _pages.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => OnboardingPage(data: _pages[i]),
              ),
            ),
            ResponsiveCenter(
              padding: const EdgeInsets.fromLTRB(
                AppSpacing.page,
                0,
                AppSpacing.page,
                AppSpacing.lg,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  PageDots(count: _pages.length, index: _index),
                  const SizedBox(height: AppSpacing.lg),
                  FilledButton(
                    onPressed: _next,
                    child: AnimatedSwitcher(
                      duration: AppMotion.short,
                      child: Text(
                        _isLast ? 'Get started' : 'Next',
                        key: ValueKey(_isLast),
                      ),
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  OutlinedButton(
                    onPressed: () => context.go(AppRoutes.login),
                    child: const Text('I already have an account'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
