import 'package:flutter/material.dart';

import '../../app/theme/app_tokens.dart';

/// The GROUPMATE+ logo mark: three overlapping circles (the group) with a
/// saffron "+" badge.
class BrandMark extends StatelessWidget {
  const BrandMark({super.key, this.size = 64, this.onPrimary = false});

  final double size;

  /// Draw for placement on a primary-coloured background.
  final bool onPrimary;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tile = onPrimary ? scheme.onPrimary : scheme.primary;
    final glyph = onPrimary ? scheme.primary : scheme.onPrimary;

    return Semantics(
      label: 'GROUPMATE+ logo',
      image: true,
      child: SizedBox.square(
        dimension: size,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: tile,
            borderRadius: BorderRadius.circular(size * 0.28),
          ),
          child: Stack(
            children: [
              Center(
                child: Icon(
                  Icons.groups_rounded,
                  size: size * 0.58,
                  color: glyph,
                ),
              ),
              PositionedDirectional(
                top: size * 0.1,
                end: size * 0.1,
                child: Container(
                  width: size * 0.26,
                  height: size * 0.26,
                  decoration: BoxDecoration(
                    color: AppColors.brandAccent,
                    shape: BoxShape.circle,
                    border: Border.all(color: tile, width: size * 0.03),
                  ),
                  child: Icon(
                    Icons.add,
                    size: size * 0.18,
                    color: Colors.white,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Logo mark with the wordmark beside or below it.
class BrandLockup extends StatelessWidget {
  const BrandLockup({
    super.key,
    this.markSize = 40,
    this.vertical = false,
    this.onPrimary = false,
  });

  final double markSize;
  final bool vertical;
  final bool onPrimary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = onPrimary
        ? theme.colorScheme.onPrimary
        : theme.colorScheme.onSurface;
    final wordmark = Text.rich(
      TextSpan(
        text: 'GROUPMATE',
        children: [
          TextSpan(
            text: '+',
            style: TextStyle(
              color: onPrimary
                  ? AppColors.brandAccent
                  : theme.colorScheme.primary,
            ),
          ),
        ],
      ),
      style:
          (vertical
                  ? theme.textTheme.headlineMedium
                  : theme.textTheme.titleLarge)
              ?.copyWith(
                color: color,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
    );
    final children = [
      BrandMark(size: markSize, onPrimary: onPrimary),
      SizedBox(width: AppSpacing.sm, height: AppSpacing.md),
      ExcludeSemantics(child: wordmark),
    ];
    return vertical
        ? Column(mainAxisSize: MainAxisSize.min, children: children)
        : Row(mainAxisSize: MainAxisSize.min, children: children);
  }
}
