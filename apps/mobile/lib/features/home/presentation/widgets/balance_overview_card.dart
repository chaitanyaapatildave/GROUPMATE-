import 'package:flutter/material.dart';

import '../../../../app/theme/app_tokens.dart';

/// Headline card for the user's overall position across groups.
///
/// Shows the empty state only. Amounts will come from server-computed
/// balances (integer paise, formatted via `contracts/currencies.json`) in
/// Phase 1.3; the client never computes them here.
class BalanceOverviewCard extends StatelessWidget {
  const BalanceOverviewCard({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final onCard = scheme.onPrimary;

    return Container(
      padding: const EdgeInsets.all(AppSpacing.lg),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(AppRadius.xl),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [
            scheme.primary,
            Color.lerp(scheme.primary, scheme.tertiary, 0.45)!,
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Overall balance',
            style: theme.textTheme.labelLarge?.copyWith(
              color: onCard.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: AppSpacing.xs),
          Text(
            'No balances yet',
            style: theme.textTheme.headlineMedium?.copyWith(color: onCard),
          ),
          const SizedBox(height: AppSpacing.xxs),
          Text(
            'Add an expense in a group to start tracking who owes whom.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: onCard.withValues(alpha: 0.85),
            ),
          ),
          const SizedBox(height: AppSpacing.lg),
          Row(
            children: [
              Expanded(
                child: _Stat(
                  icon: Icons.south_west_rounded,
                  label: "You're owed",
                  color: onCard,
                ),
              ),
              Container(
                width: 1,
                height: 36,
                color: onCard.withValues(alpha: 0.3),
              ),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: _Stat(
                  icon: Icons.north_east_rounded,
                  label: 'You owe',
                  color: onCard,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat({required this.icon, required this.label, required this.color});

  final IconData icon;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return MergeSemantics(
      child: Row(
        children: [
          Icon(icon, size: 18, color: color.withValues(alpha: 0.85)),
          const SizedBox(width: AppSpacing.xs),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: color.withValues(alpha: 0.85),
                  ),
                ),
                // No figure until real balances exist.
                Text(
                  '—',
                  semanticsLabel: 'No data',
                  style: theme.textTheme.titleMedium?.copyWith(color: color),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
