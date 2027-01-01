import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../core/theme/app_colors.dart';
import '../../state/app_state.dart';
import '../widgets/coaching_moment_card.dart';

class RecapScreen extends StatelessWidget {
  const RecapScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final recap = appState.latestRecap;

    if (recap == null) {
      return Scaffold(
        appBar: AppBar(),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    if (recap.isEmptySession) {
      return Scaffold(
        appBar: AppBar(),
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.chat_bubble_outline_rounded,
                  size: 56,
                  color: AppColors.textSecondary,
                ),
                const SizedBox(height: 16),
                Text(
                  "You didn't start a conversation this time",
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                ),
                const SizedBox(height: 8),
                Text(
                  'No session was saved to your history or progress.',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                        color: AppColors.textSecondary,
                      ),
                ),
                const SizedBox(height: 28),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      shape: const StadiumBorder(),
                      padding: const EdgeInsets.symmetric(vertical: 16),
                    ),
                    onPressed: () {
                      Navigator.of(context).popUntil((r) => r.isFirst);
                      appState.startSession().catchError((_) {});
                    },
                    child: const Text('Start again'),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final improvements = recap.focusAreas
        .where((a) => !a.startsWith('Next focus:'))
        .toList();
    final nextFocusList = recap.focusAreas
        .where((a) => a.startsWith('Next focus:'))
        .map((a) => a.replaceFirst('Next focus:', '').trim())
        .toList();

    final metaParts = <String>[];
    if (recap.date != null) {
      final d = recap.date!.toLocal();
      metaParts.add(
        '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}',
      );
    }
    if (recap.durationSeconds > 0) {
      final mins = recap.durationSeconds ~/ 60;
      final secs = recap.durationSeconds % 60;
      metaParts.add(mins > 0 ? '${mins}m ${secs}s' : '${secs}s');
    }
    if (recap.turnCount > 0) {
      metaParts.add(
        '${recap.turnCount} ${recap.turnCount == 1 ? 'turn' : 'turns'}',
      );
    }

    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        actions: [
          IconButton(
            onPressed: recap.isFlagged
                ? null
                : () => appState.flagFeedback(
                      targetType: 'recap',
                      targetId: recap.sessionId,
                    ),
            tooltip: recap.isFlagged
                ? 'Reported'
                : 'Report inaccurate or unhelpful',
            icon: Icon(
              recap.isFlagged ? Icons.flag : Icons.outlined_flag,
              color: recap.isFlagged
                  ? AppColors.textDisabled
                  : AppColors.textSecondary,
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          children: [
            const Icon(
              Icons.bar_chart_rounded,
              size: 42,
              color: AppColors.primary,
            ),
            const SizedBox(height: 12),
            Text(
              recap.title?.isNotEmpty == true
                  ? recap.title!
                  : 'Great conversation!',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
            ),
            const SizedBox(height: 4),
            Text(
              metaParts.isNotEmpty
                  ? metaParts.join(' · ')
                  : "Here's your recap.",
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: AppColors.textSecondary,
                  ),
            ),
            const SizedBox(height: 24),
            _RecapHighlightCard(
              icon: Icons.check,
              iconColor: AppColors.success,
              title: 'What you did well',
              body: recap.strengths.isNotEmpty
                  ? recap.strengths.join('\n')
                  : recap.summary,
            ),
            if (improvements.isNotEmpty) ...[
              const SizedBox(height: 12),
              _RecapHighlightCard(
                icon: Icons.star_rounded,
                iconColor: AppColors.warning,
                title: 'Something to improve',
                body: improvements.join('\n'),
              ),
            ],
            if (nextFocusList.isNotEmpty) ...[
              const SizedBox(height: 12),
              _RecapHighlightCard(
                icon: Icons.track_changes,
                iconColor: AppColors.info,
                title: 'Your next focus',
                body: nextFocusList.join('\n'),
              ),
            ],
            if (recap.coachingMoments.isNotEmpty) ...[
              const SizedBox(height: 20),
              Text(
                'You said → Better',
                style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: AppColors.textPrimary,
                    ),
              ),
              const SizedBox(height: 8),
              ...recap.coachingMoments.take(3).map(
                (m) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: CoachingCard(
                    moment: m,
                    onFlag: () => appState.flagFeedback(
                      targetType: 'coaching_moment',
                      targetId: m.id,
                    ),
                  ),
                ),
              ),
            ],
            const SizedBox(height: 28),
            if (nextFocusList.isNotEmpty) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  onPressed: () {
                    Navigator.of(context).popUntil((r) => r.isFirst);
                    appState.startSession().catchError((_) {});
                  },
                  child: const Text('Practise this'),
                ),
              ),
              const SizedBox(height: 10),
              SizedBox(
                width: double.infinity,
                child: OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  onPressed: () {
                    Navigator.of(context).popUntil((r) => r.isFirst);
                    appState.startSession().catchError((_) {});
                  },
                  child: const Text('Start new chat'),
                ),
              ),
            ] else
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    shape: const StadiumBorder(),
                    padding: const EdgeInsets.symmetric(vertical: 16),
                  ),
                  onPressed: () {
                    Navigator.of(context).popUntil((r) => r.isFirst);
                    appState.startSession().catchError((_) {});
                  },
                  child: const Text('Start new chat'),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _RecapHighlightCard extends StatelessWidget {
  const _RecapHighlightCard({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: iconColor,
              child: Icon(icon, color: Colors.white, size: 20),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: AppColors.textPrimary,
                        ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    body,
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: AppColors.textSecondary,
                        ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
