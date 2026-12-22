import 'package:flutter/material.dart';
import '../../core/theme/app_colors.dart';
import '../../models/coaching_moment.dart';

typedef CoachingMomentCard = CoachingCard;

/// Compact CoachingCard showing the corrected phrase with inline `*...*` highlights.
class CoachingCard extends StatelessWidget {
  const CoachingCard({
    super.key,
    required this.moment,
    required this.onFlag,
    this.onAcknowledge,
  });

  final CoachingMoment moment;
  final VoidCallback onFlag;
  final VoidCallback? onAcknowledge;

  /// Parses `*...*`, `**...**`, or `~...~` segments into highlighted TextSpans.
  List<TextSpan> _buildHighlightedSpans(
    String text, {
    required TextStyle baseStyle,
    required Color highlightColor,
  }) {
    final pattern = RegExp(r'(\*\*[^*]+\*\*|\*[^*]+\*|~[^~]+~)');
    final spans = <TextSpan>[];
    var start = 0;

    for (final match in pattern.allMatches(text)) {
      if (match.start > start) {
        spans.add(TextSpan(
          text: text.substring(start, match.start),
          style: baseStyle,
        ));
      }
      var token = match.group(0)!;
      if (token.startsWith('**') && token.endsWith('**')) {
        token = token.substring(2, token.length - 2);
      } else {
        token = token.substring(1, token.length - 1);
      }
      spans.add(TextSpan(
        text: token,
        style: baseStyle.copyWith(
          color: highlightColor,
          fontWeight: FontWeight.w700,
        ),
      ));
      start = match.end;
    }

    if (start < text.length) {
      spans.add(TextSpan(
        text: text.substring(start),
        style: baseStyle,
      ));
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final baseBody = textTheme.bodyLarge ??
        const TextStyle(fontSize: 16, color: AppColors.textPrimary);
    final categoryLabel =
        moment.category == 'correction' ? 'Correction' : 'Naturalness';

    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.sand.withValues(alpha: 0.9)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: AppColors.surfaceBrand,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    categoryLabel,
                    style: textTheme.labelSmall?.copyWith(
                      color: AppColors.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: moment.isFlagged ? null : onFlag,
                  tooltip: moment.isFlagged
                      ? 'Reported'
                      : 'Report inaccurate or unhelpful',
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  icon: Icon(
                    moment.isFlagged ? Icons.flag : Icons.outlined_flag,
                    size: 20,
                    color: moment.isFlagged
                        ? AppColors.textDisabled
                        : AppColors.textSecondary,
                  ),
                ),
              ],
            ),
            if (moment.suggestedText.isNotEmpty) ...[
              const SizedBox(height: 10),
              RichText(
                text: TextSpan(
                  children: _buildHighlightedSpans(
                    moment.suggestedText,
                    baseStyle: baseBody.copyWith(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w500,
                    ),
                    highlightColor: AppColors.success,
                  ),
                ),
              ),
            ],
            if (moment.explanation.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text(
                'Tip: ${moment.explanation}',
                style: textTheme.bodySmall?.copyWith(
                  color: AppColors.textSecondary,
                ),
              ),
            ],
            if (onAcknowledge != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: onAcknowledge,
                  child: const Text('Got it'),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
