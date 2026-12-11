import 'package:flutter/material.dart';
import '../utils/constants.dart';

enum MetricPillSize {
  small,
  medium,
}

class MetricPill extends StatelessWidget {
  final String label;
  final String? value;
  final IconData? icon;
  final Color? color;
  final Color? backgroundColor;
  final bool isOutlined;
  final MetricPillSize size;
  final VoidCallback? onTap;

  const MetricPill({
    super.key,
    required this.label,
    this.value,
    this.icon,
    this.color,
    this.backgroundColor,
    this.isOutlined = false,
    this.size = MetricPillSize.medium,
    this.onTap,
  });

  const MetricPill.score({
    super.key,
    required this.label,
    required this.value,
    this.icon,
    required this.color,
    this.onTap,
  })  : backgroundColor = null,
        isOutlined = false,
        size = MetricPillSize.medium;

  const MetricPill.status({
    super.key,
    required this.label,
    this.icon,
    required this.color,
    this.onTap,
  })  : value = null,
        backgroundColor = null,
        isOutlined = false,
        size = MetricPillSize.small;

  @override
  Widget build(BuildContext context) {
    final effectiveColor = color ?? AppColors.primary;
    final effectiveBg = backgroundColor ??
        (isOutlined ? Colors.transparent : effectiveColor.withValues(alpha: 0.1));

    final isSmall = size == MetricPillSize.small;
    final horizontalPad = isSmall ? 8.0 : 12.0;
    final verticalPad = isSmall ? 3.0 : 6.0;
    final iconSize = isSmall ? 13.0 : 16.0;
    final fontSize = isSmall ? 11.5 : 13.0;

    Widget pill = Container(
      padding: EdgeInsets.symmetric(
        horizontal: horizontalPad,
        vertical: verticalPad,
      ),
      decoration: BoxDecoration(
        color: effectiveBg,
        borderRadius: BorderRadius.circular(AppRadii.pill),
        border: Border.all(
          color: isOutlined
              ? effectiveColor.withValues(alpha: 0.4)
              : effectiveColor.withValues(alpha: 0.18),
          width: 1,
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (icon != null) ...[
            Icon(icon, size: iconSize, color: effectiveColor),
            SizedBox(width: isSmall ? 4.0 : 6.0),
          ],
          Text(
            label,
            style: TextStyle(
              fontSize: fontSize,
              fontWeight: FontWeight.w600,
              color: effectiveColor,
              letterSpacing: 0.1,
            ),
          ),
          if (value != null) ...[
            const SizedBox(width: 4),
            Text(
              value!,
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w700,
                color: effectiveColor,
                letterSpacing: 0.1,
              ),
            ),
          ],
        ],
      ),
    );

    if (onTap != null) {
      return GestureDetector(
        onTap: onTap,
        child: pill,
      );
    }

    return pill;
  }
}
