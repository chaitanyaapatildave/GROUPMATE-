import 'package:flutter/material.dart';

import '../../app/theme/app_tokens.dart';

/// Centres [child] horizontally and caps its width so forms and content stay
/// readable on tablets, foldables and landscape phones.
class ResponsiveCenter extends StatelessWidget {
  const ResponsiveCenter({
    super.key,
    required this.child,
    this.maxWidth = AppBreakpoints.formMaxWidth,
    this.padding = const EdgeInsets.symmetric(horizontal: AppSpacing.page),
  });

  final Widget child;
  final double maxWidth;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: AlignmentDirectional.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
