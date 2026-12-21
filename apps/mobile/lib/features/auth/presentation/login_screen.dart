import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_flags.dart';
import '../../../app/app_routes.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/widgets/labeled_divider.dart';
import 'widgets/auth_method_form.dart';
import 'widgets/auth_scaffold.dart';
import 'widgets/provider_sign_in_buttons.dart';
import 'widgets/sign_in_unavailable.dart';

class LoginScreen extends StatelessWidget {
  const LoginScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void unavailable() => showSignInUnavailable(context);

    return AuthScaffold(
      title: 'Welcome back',
      subtitle: 'Sign in to see your groups, balances and plans.',
      onBack: () => context.go(AppRoutes.welcome),
      footer: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('New to GROUPMATE+?', style: theme.textTheme.bodyMedium),
              TextButton(
                onPressed: () => context.go(AppRoutes.signUp),
                child: const Text('Create account'),
              ),
            ],
          ),
          if (AppFlags.dashboardPreview)
            TextButton.icon(
              onPressed: () => context.go(AppRoutes.home),
              icon: const Icon(Icons.developer_mode, size: 18),
              label: const Text('Preview dashboard (debug build only)'),
            ),
        ],
      ),
      children: [
        ProviderSignInButtons(onGoogle: unavailable, onApple: unavailable),
        const SizedBox(height: AppSpacing.lg),
        const LabeledDivider(label: 'or continue with'),
        const SizedBox(height: AppSpacing.lg),
        AuthMethodForm(onSubmit: (_) => unavailable()),
      ],
    );
  }
}
