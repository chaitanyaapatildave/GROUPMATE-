import 'package:flutter/material.dart';

import '../../../../app/app_flags.dart';
import '../../../../app/theme/app_tokens.dart';
import '../../../../core/widgets/brand_mark.dart';
import '../../../../core/widgets/empty_state_card.dart';
import '../../../../core/widgets/fade_slide_in.dart';
import '../../../../core/widgets/responsive_center.dart';
import '../../../../core/widgets/section_header.dart';
import 'balance_overview_card.dart';
import 'quick_action_grid.dart';

/// Home tab: balance overview, quick actions, groups and recent activity.
class DashboardTab extends StatelessWidget {
  const DashboardTab({super.key});

  void _notYetAvailable(BuildContext context) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Groups and expenses arrive in a later milestone.'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    void unavailable() => _notYetAvailable(context);

    final sections = <Widget>[
      Row(
        children: [
          const BrandLockup(markSize: 36),
          const Spacer(),
          IconButton(
            tooltip: 'Notifications',
            onPressed: unavailable,
            icon: const Icon(Icons.notifications_none_rounded),
          ),
        ],
      ),
      const SizedBox(height: AppSpacing.lg),
      if (AppFlags.dashboardPreview) ...[
        const _PreviewBanner(),
        const SizedBox(height: AppSpacing.md),
      ],
      Text('Namaste!', style: theme.textTheme.headlineMedium),
      const SizedBox(height: AppSpacing.xxs),
      Text(
        "Here's where your groups stand.",
        style: theme.textTheme.bodyLarge?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
      const SizedBox(height: AppSpacing.lg),
      const BalanceOverviewCard(),
      const SizedBox(height: AppSpacing.xl),
      const SectionHeader(title: 'Quick actions'),
      QuickActionGrid(
        actions: [
          QuickAction(Icons.group_add_rounded, 'Create group', unavailable),
          QuickAction(Icons.link_rounded, 'Join group', unavailable),
          QuickAction(Icons.add_card_rounded, 'Add expense', unavailable),
          QuickAction(Icons.handshake_rounded, 'Settle up', unavailable),
        ],
      ),
      const SizedBox(height: AppSpacing.xl),
      const SectionHeader(title: 'Your groups'),
      EmptyStateCard(
        icon: Icons.luggage_rounded,
        title: 'No groups yet',
        message:
            'Create a group for a trip, your flat, a family event or '
            'your team, then invite everyone.',
        action: FilledButton.tonalIcon(
          onPressed: unavailable,
          icon: const Icon(Icons.add),
          label: const Text('Create a group'),
        ),
      ),
      const SizedBox(height: AppSpacing.xl),
      const SectionHeader(title: 'Recent activity'),
      const EmptyStateCard(
        icon: Icons.history_rounded,
        title: 'Nothing here yet',
        message: 'Expenses and settlements from your groups will show up here.',
      ),
    ];

    return ListView(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.md),
      children: [
        ResponsiveCenter(
          maxWidth: AppBreakpoints.contentMaxWidth,
          child: FadeSlideIn(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: sections,
            ),
          ),
        ),
      ],
    );
  }
}

class _PreviewBanner extends StatelessWidget {
  const _PreviewBanner();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: AppSpacing.md,
        vertical: AppSpacing.sm,
      ),
      decoration: BoxDecoration(
        color: scheme.tertiaryContainer,
        borderRadius: BorderRadius.circular(AppRadius.md),
      ),
      child: Row(
        children: [
          Icon(Icons.visibility_outlined, color: scheme.onTertiaryContainer),
          const SizedBox(width: AppSpacing.sm),
          Expanded(
            child: Text(
              'UI preview (debug build). Not signed in; no data is loaded.',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: scheme.onTertiaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
