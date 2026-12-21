import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/widgets/labeled_divider.dart';
import 'widgets/auth_method_form.dart';
import 'widgets/auth_scaffold.dart';
import 'widgets/provider_sign_in_buttons.dart';
import 'widgets/sign_in_unavailable.dart';

/// Account creation entry point.
///
/// The age declaration (D-05) is deliberately not here: SECURITY §9.1 puts a
/// neutral month/year-of-birth screen in onboarding, after first sign-in.
class SignUpScreen extends StatelessWidget {
  const SignUpScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void unavailable() => showSignInUnavailable(context);

    return AuthScaffold(
      title: 'Create your account',
      subtitle: 'Start a group for your trip, flat, family or team in minutes.',
      onBack: () => context.go(AppRoutes.welcome),
      footer: Wrap(
        alignment: WrapAlignment.center,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Text('Already have an account?', style: theme.textTheme.bodyMedium),
          TextButton(
            onPressed: () => context.go(AppRoutes.login),
            child: const Text('Sign in'),
          ),
        ],
      ),
      children: [
        ProviderSignInButtons(onGoogle: unavailable, onApple: unavailable),
        const SizedBox(height: AppSpacing.lg),
        const LabeledDivider(label: 'or sign up with'),
        const SizedBox(height: AppSpacing.lg),
        AuthMethodForm(askForName: true, onSubmit: (_) => unavailable()),
        const SizedBox(height: AppSpacing.md),
        Text(
          "You'll finish setting up your profile after you verify your "
          'email or phone.',
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}
