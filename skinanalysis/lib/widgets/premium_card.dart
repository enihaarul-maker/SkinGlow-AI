import 'package:flutter/material.dart';
import '../utils/constants.dart';

enum PremiumCardVariant {
  elevated,
  outlined,
  subtle,
  gradient,
}

class PremiumCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double? width;
  final double? height;
  final PremiumCardVariant variant;
  final Color? backgroundColor;
  final Gradient? gradient;
  final double? borderRadius;
  final VoidCallback? onTap;
  final Border? border;
  final List<BoxShadow>? shadows;
  final Clip clipBehavior;

  const PremiumCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.margin,
    this.width,
    this.height,
    this.variant = PremiumCardVariant.elevated,
    this.backgroundColor,
    this.gradient,
    this.borderRadius,
    this.onTap,
    this.border,
    this.shadows,
    this.clipBehavior = Clip.antiAlias,
  });

  const PremiumCard.outlined({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.margin,
    this.width,
    this.height,
    this.backgroundColor = Colors.white,
    this.borderRadius,
    this.onTap,
    this.border,
    this.shadows = const [],
    this.clipBehavior = Clip.antiAlias,
  })  : variant = PremiumCardVariant.outlined,
        gradient = null;

  const PremiumCard.subtle({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.margin,
    this.width,
    this.height,
    this.backgroundColor = AppColors.surfaceLavender,
    this.borderRadius,
    this.onTap,
    this.border,
    this.shadows = const [],
    this.clipBehavior = Clip.antiAlias,
  })  : variant = PremiumCardVariant.subtle,
        gradient = null;

  const PremiumCard.gradient({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(AppSpacing.lg),
    this.margin,
    this.width,
    this.height,
    this.gradient = AppColors.primaryGradient,
    this.borderRadius,
    this.onTap,
    this.border,
    this.shadows,
    this.clipBehavior = Clip.antiAlias,
  })  : variant = PremiumCardVariant.gradient,
        backgroundColor = null;

  @override
  Widget build(BuildContext context) {
    final effectiveRadius = BorderRadius.circular(borderRadius ?? AppRadii.card);

    Color? effectiveBg;
    Gradient? effectiveGradient = gradient;
    Border? effectiveBorder = border;
    List<BoxShadow>? effectiveShadows = shadows;

    switch (variant) {
      case PremiumCardVariant.elevated:
        effectiveBg = backgroundColor ?? Colors.white;
        effectiveBorder ??= Border.all(color: AppColors.borderLight, width: 1);
        effectiveShadows ??= const [
          BoxShadow(
            color: AppColors.cardShadow,
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ];
        break;
      case PremiumCardVariant.outlined:
        effectiveBg = backgroundColor ?? Colors.white;
        effectiveBorder ??= Border.all(color: AppColors.border, width: 1.2);
        effectiveShadows ??= const [];
        break;
      case PremiumCardVariant.subtle:
        effectiveBg = backgroundColor ?? AppColors.surfaceLavender;
        effectiveBorder ??= Border.all(color: AppColors.borderLight, width: 1);
        effectiveShadows ??= const [];
        break;
      case PremiumCardVariant.gradient:
        effectiveBg = null;
        effectiveGradient ??= AppColors.primaryGradient;
        effectiveShadows ??= const [
          BoxShadow(
            color: AppColors.cardShadow,
            blurRadius: 14,
            offset: Offset(0, 4),
          ),
        ];
        break;
    }

    Widget content = Container(
      width: width,
      height: height,
      padding: padding,
      child: child,
    );

    if (onTap != null) {
      content = Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: effectiveRadius,
          onTap: onTap,
          child: content,
        ),
      );
    }

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        color: effectiveBg,
        gradient: effectiveGradient,
        borderRadius: effectiveRadius,
        border: effectiveBorder,
        boxShadow: effectiveShadows,
      ),
      clipBehavior: clipBehavior,
      child: content,
    );
  }
}
