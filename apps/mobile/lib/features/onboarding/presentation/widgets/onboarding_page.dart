import 'package:flutter/material.dart';

import '../../../../app/theme/app_tokens.dart';
import '../../../../core/widgets/responsive_center.dart';

class OnboardingPageData {
  const OnboardingPageData({
    required this.icon,
    required this.secondaryIcon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final IconData secondaryIcon;
  final String title;
  final String body;
}

/// One page of the welcome carousel: illustration, title and body.
class OnboardingPage extends StatelessWidget {
  const OnboardingPage({super.key, required this.data});

  final OnboardingPageData data;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        // Shrink the illustration on short screens (small phones, landscape).
        final art = (constraints.maxHeight * 0.45).clamp(120.0, 260.0);
        return SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: constraints.maxHeight),
            child: ResponsiveCenter(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _Illustration(data: data, size: art),
                  const SizedBox(height: AppSpacing.xl),
                  Semantics(
                    header: true,
                    child: Text(
                      data.title,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineSmall,
                    ),
                  ),
                  const SizedBox(height: AppSpacing.sm),
                  Text(
                    data.body,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Illustration extends StatelessWidget {
  const _Illustration({required this.data, required this.size});

  final OnboardingPageData data;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return ExcludeSemantics(
      child: SizedBox.square(
        dimension: size,
        child: Stack(
          alignment: Alignment.center,
          children: [
            Container(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    scheme.primaryContainer,
                    scheme.primaryContainer.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
            Container(
              width: size * 0.58,
              height: size * 0.58,
              decoration: BoxDecoration(
                color: scheme.primary,
                borderRadius: BorderRadius.circular(size * 0.16),
                boxShadow: [
                  BoxShadow(
                    color: scheme.primary.withValues(alpha: 0.3),
                    blurRadius: 24,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Icon(data.icon, size: size * 0.3, color: scheme.onPrimary),
            ),
            PositionedDirectional(
              end: size * 0.08,
              top: size * 0.14,
              child: Container(
                padding: EdgeInsets.all(size * 0.05),
                decoration: BoxDecoration(
                  color: scheme.tertiaryContainer,
                  shape: BoxShape.circle,
                  border: Border.all(color: scheme.surface, width: 3),
                ),
                child: Icon(
                  data.secondaryIcon,
                  size: size * 0.12,
                  color: scheme.onTertiaryContainer,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
