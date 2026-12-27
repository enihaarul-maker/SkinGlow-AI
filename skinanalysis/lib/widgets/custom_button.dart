import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../utils/constants.dart';

enum CustomButtonVariant {
  primary,
  outlined,
  secondary,
}

class CustomButton extends StatefulWidget {
  final String text;
  final VoidCallback? onPressed;
  final bool isLoading;
  final bool isOutlined;
  final CustomButtonVariant? variant;
  final IconData? icon;
  final double? width;
  final double? height;
  final double? borderRadius;

  const CustomButton({
    super.key,
    required this.text,
    this.onPressed,
    this.isLoading = false,
    this.isOutlined = false,
    this.variant,
    this.icon,
    this.width,
    this.height = 54,
    this.borderRadius,
  });

  @override
  State<CustomButton> createState() => _CustomButtonState();
}

class _CustomButtonState extends State<CustomButton>
    with SingleTickerProviderStateMixin {
  late AnimationController _controller;
  late Animation<double> _scaleAnimation;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      duration: const Duration(milliseconds: 140),
      vsync: this,
    );
    _scaleAnimation = Tween<double>(begin: 1.0, end: 0.97).animate(
      CurvedAnimation(parent: _controller, curve: Curves.easeOutCubic),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  CustomButtonVariant get _effectiveVariant {
    if (widget.variant != null) return widget.variant!;
    return widget.isOutlined ? CustomButtonVariant.outlined : CustomButtonVariant.primary;
  }

  @override
  Widget build(BuildContext context) {
    final isEnabled = widget.onPressed != null && !widget.isLoading;
    final variant = _effectiveVariant;
    final radius = widget.borderRadius ?? AppRadii.lg;

    Color textColor;
    Color iconColor;
    Gradient? gradient;
    Color? backgroundColor;
    Border? border;
    List<BoxShadow>? shadows;

    switch (variant) {
      case CustomButtonVariant.primary:
        textColor = Colors.white;
        iconColor = Colors.white;
        gradient = isEnabled ? AppColors.primaryGradient : null;
        backgroundColor = isEnabled ? null : AppColors.border;
        border = null;
        shadows = isEnabled
            ? [
                BoxShadow(
                  color: AppColors.primary.withValues(alpha: 0.16),
                  blurRadius: 10,
                  offset: const Offset(0, 3),
                ),
              ]
            : null;
        break;
      case CustomButtonVariant.outlined:
        textColor = isEnabled ? AppColors.primary : AppColors.textLight;
        iconColor = isEnabled ? AppColors.primary : AppColors.textLight;
        gradient = null;
        backgroundColor = Colors.white;
        border = Border.all(
          color: isEnabled ? AppColors.border : AppColors.borderLight,
          width: 1.4,
        );
        shadows = isEnabled
            ? [
                BoxShadow(
                  color: AppColors.cardShadow,
                  blurRadius: 6,
                  offset: const Offset(0, 2),
                ),
              ]
            : null;
        break;
      case CustomButtonVariant.secondary:
        textColor = isEnabled ? AppColors.primary : AppColors.textLight;
        iconColor = isEnabled ? AppColors.primary : AppColors.textLight;
        gradient = null;
        backgroundColor = isEnabled ? AppColors.primarySubtle : AppColors.surfaceSubtle;
        border = Border.all(
          color: isEnabled ? AppColors.accent : AppColors.borderLight,
          width: 1.0,
        );
        shadows = null;
        break;
    }

    return Semantics(
      button: true,
      enabled: isEnabled,
      label: widget.text,
      excludeSemantics: true,
      onTap: isEnabled ? widget.onPressed : null,
      child: GestureDetector(
        onTapDown: isEnabled ? (_) => _controller.forward() : null,
        onTapUp: isEnabled
            ? (_) {
                _controller.reverse();
                HapticFeedback.lightImpact();
              }
            : null,
        onTapCancel: isEnabled ? () => _controller.reverse() : null,
        child: AnimatedBuilder(
          animation: _scaleAnimation,
          builder: (context, child) {
            return Transform.scale(
              scale: _scaleAnimation.value,
              child: child,
            );
          },
          child: Container(
            width: widget.width ?? double.infinity,
            height: widget.height,
            decoration: BoxDecoration(
              gradient: gradient,
              color: backgroundColor,
              borderRadius: BorderRadius.circular(radius),
              border: border,
              boxShadow: shadows,
            ),
            child: Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: isEnabled ? widget.onPressed : null,
                borderRadius: BorderRadius.circular(radius),
                child: Center(
                  child: widget.isLoading
                      ? SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.2,
                            color: variant == CustomButtonVariant.primary
                                ? Colors.white
                                : AppColors.primary,
                          ),
                        )
                      : Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (widget.icon != null) ...[
                                Icon(
                                  widget.icon,
                                  color: iconColor,
                                  size: 19,
                                ),
                                const SizedBox(width: 8),
                              ],
                              Flexible(
                                child: Text(
                                  widget.text,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w600,
                                    color: textColor,
                                    letterSpacing: 0.1,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
