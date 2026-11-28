import 'package:flutter/material.dart';

/// Key-value detail row supporting Dynamic Type / 200% font scale without overflow.
class DetailsRow extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final TextStyle? labelStyle;
  final TextStyle? valueStyle;
  final EdgeInsetsGeometry padding;

  const DetailsRow({
    super.key,
    required this.icon,
    required this.label,
    required this.value,
    this.labelStyle,
    this.valueStyle,
    this.padding = const EdgeInsets.only(bottom: 12),
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scaled = MediaQuery.textScalerOf(context).scale(15) / 15.0;
    final stackVertically = scaled >= 1.35;

    final labelWidget = Text(
      label,
      style: labelStyle ??
          theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
    );

    final valueWidget = Text(
      value,
      style: valueStyle ??
          theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
      textAlign: stackVertically ? TextAlign.start : TextAlign.right,
      softWrap: true,
    );

    return Padding(
      padding: padding,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Icon(
              icon,
              size: 18,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          if (stackVertically)
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  labelWidget,
                  const SizedBox(height: 2),
                  valueWidget,
                ],
              ),
            )
          else ...[
            Expanded(child: labelWidget),
            const SizedBox(width: 12),
            Flexible(child: valueWidget),
          ],
        ],
      ),
    );
  }
}
