import 'package:flutter/material.dart';
import 'package:pennypilot/src/core/theme/app_tokens.dart';
import 'package:shimmer/shimmer.dart';

class TransactionShimmer extends StatelessWidget {
  const TransactionShimmer({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final tokens = AppTokens.of(context);
    final placeholderColor = theme.colorScheme.surface;
    final radius = BorderRadius.circular(tokens.radiusSm);

    return Shimmer.fromColors(
      baseColor: theme.colorScheme.surfaceContainerHighest,
      highlightColor: placeholderColor,
      child: ListView.builder(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        itemCount: 5,
        itemBuilder: (context, index) {
          return Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spaceMd,
              vertical: tokens.spaceSm,
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: placeholderColor,
                    borderRadius: BorderRadius.circular(tokens.radiusControl),
                  ),
                ),
                SizedBox(width: tokens.spaceMd),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: double.infinity,
                        height: 14,
                        decoration: BoxDecoration(
                          color: placeholderColor,
                          borderRadius: radius,
                        ),
                      ),
                      SizedBox(height: tokens.spaceSm),
                      Container(
                        width: 110,
                        height: 10,
                        decoration: BoxDecoration(
                          color: placeholderColor,
                          borderRadius: radius,
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(width: tokens.spaceMd),
                Container(
                  width: 60,
                  height: 14,
                  decoration: BoxDecoration(
                    color: placeholderColor,
                    borderRadius: radius,
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
