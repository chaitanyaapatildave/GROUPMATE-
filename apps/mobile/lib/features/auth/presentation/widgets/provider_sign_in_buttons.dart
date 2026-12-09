import 'package:flutter/material.dart';

import '../../../../app/theme/app_tokens.dart';

/// "Continue with Google" and "Continue with Apple" buttons.
///
/// Google is listed first (SECURITY §2, decision D-02). Official provider
/// logos are added with the real sign-in integration in Phase 1.2, following
/// each provider's branding guidelines.
class ProviderSignInButtons extends StatelessWidget {
  const ProviderSignInButtons({
    super.key,
    required this.onGoogle,
    required this.onApple,
  });

  final VoidCallback onGoogle;
  final VoidCallback onApple;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        OutlinedButton.icon(
          onPressed: onGoogle,
          icon: const Icon(Icons.account_circle_outlined),
          label: const Text('Continue with Google'),
        ),
        const SizedBox(height: AppSpacing.sm),
        OutlinedButton.icon(
          onPressed: onApple,
          icon: const Icon(Icons.apple),
          label: const Text('Continue with Apple'),
        ),
      ],
    );
  }
}
