import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/app_routes.dart';
import '../../../app/theme/app_tokens.dart';
import '../../../core/widgets/empty_state_card.dart';
import '../../../core/widgets/responsive_center.dart';
import 'widgets/dashboard_tab.dart';

/// Signed-in shell: bottom navigation on phones, navigation rail on wider
/// screens.
///
/// This build has no data layer. Every section shows its empty state; nothing
/// is invented. Groups, balances and activity are wired in Phases 1.2–1.3.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _index = 0;

  static const _destinations = [
    (icon: Icons.home_outlined, selected: Icons.home_rounded, label: 'Home'),
    (
      icon: Icons.groups_outlined,
      selected: Icons.groups_rounded,
      label: 'Groups',
    ),
    (
      icon: Icons.receipt_long_outlined,
      selected: Icons.receipt_long_rounded,
      label: 'Activity',
    ),
    (
      icon: Icons.person_outline_rounded,
      selected: Icons.person_rounded,
      label: 'Account',
    ),
  ];

  Widget _body() {
    switch (_index) {
      case 0:
        return const DashboardTab();
      case 1:
        return const _PlaceholderTab(
          title: 'Groups',
          child: EmptyStateCard(
            icon: Icons.groups_rounded,
            title: 'No groups yet',
            message: 'Groups you create or join will be listed here.',
          ),
        );
      case 2:
        return const _PlaceholderTab(
          title: 'Activity',
          child: EmptyStateCard(
            icon: Icons.history_rounded,
            title: 'Nothing here yet',
            message:
                'Expenses, settlements and changes in your groups '
                'will appear here.',
          ),
        );
      default:
        return _PlaceholderTab(
          title: 'Account',
          child: EmptyStateCard(
            icon: Icons.person_rounded,
            title: 'Not signed in',
            message: 'Your profile and settings appear here after you sign in.',
            action: OutlinedButton(
              onPressed: () => context.go(AppRoutes.welcome),
              child: const Text('Back to welcome'),
            ),
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= AppBreakpoints.medium;
    final body = AnimatedSwitcher(
      duration: AppMotion.short,
      child: KeyedSubtree(key: ValueKey(_index), child: _body()),
    );

    if (wide) {
      return Scaffold(
        body: SafeArea(
          child: Row(
            children: [
              NavigationRail(
                selectedIndex: _index,
                onDestinationSelected: (i) => setState(() => _index = i),
                labelType: NavigationRailLabelType.all,
                destinations: [
                  for (final d in _destinations)
                    NavigationRailDestination(
                      icon: Icon(d.icon),
                      selectedIcon: Icon(d.selected),
                      label: Text(d.label),
                    ),
                ],
              ),
              const VerticalDivider(width: 1),
              Expanded(child: body),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(bottom: false, child: body),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: [
          for (final d in _destinations)
            NavigationDestination(
              icon: Icon(d.icon),
              selectedIcon: Icon(d.selected),
              label: d.label,
            ),
        ],
      ),
    );
  }
}

class _PlaceholderTab extends StatelessWidget {
  const _PlaceholderTab({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.symmetric(vertical: AppSpacing.lg),
      children: [
        ResponsiveCenter(
          maxWidth: AppBreakpoints.contentMaxWidth,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.headlineMedium,
                ),
              ),
              const SizedBox(height: AppSpacing.lg),
              child,
            ],
          ),
        ),
      ],
    );
  }
}
