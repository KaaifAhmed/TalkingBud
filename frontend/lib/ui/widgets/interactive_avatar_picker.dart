import 'dart:async';

import 'package:flutter/material.dart';

import '../../ai/companion_personas.dart';
import '../../core/theme/app_colors.dart';
import '../../shared/widgets/companion/companion_personality.dart';
import '../../shared/widgets/companion/companion_state.dart';
import '../../shared/widgets/companion/conversation_companion.dart';

/// Reusable swipeable carousel for previewing and selecting a TalkingBud
/// companion avatar (used in both Onboarding Step 3 and Settings).
///
/// Tapping an avatar triggers its speaking animation and invokes an optional
/// [onPreviewVoice] callback (e.g., to play a bundled local voice clip with
/// zero network latency or API token cost).
class InteractiveAvatarPicker extends StatefulWidget {
  const InteractiveAvatarPicker({
    super.key,
    required this.selectedAvatarId,
    required this.onSelected,
    this.onPreviewVoice,
    this.height = 176,
  });

  final String selectedAvatarId;
  final ValueChanged<String> onSelected;
  final Future<void> Function(String)? onPreviewVoice;
  final double height;

  @override
  State<InteractiveAvatarPicker> createState() =>
      _InteractiveAvatarPickerState();
}

class _InteractiveAvatarPickerState extends State<InteractiveAvatarPicker> {
  static final List<CompanionPersona> _personas = companionPersonas.values
      .toList();

  late final PageController _pageController;
  String? _previewingAvatarId;
  Timer? _previewTimer;
  int _previewGeneration = 0;

  @override
  void initState() {
    super.initState();
    final initialIndex = _personas.indexWhere(
      (p) => p.id == widget.selectedAvatarId,
    );
    _pageController = PageController(
      initialPage: initialIndex >= 0 ? initialIndex : 0,
      viewportFraction: 0.78,
    );
  }

  @override
  void dispose() {
    _previewTimer?.cancel();
    _pageController.dispose();
    super.dispose();
  }

  void _triggerPreview(String avatarId) {
    _previewTimer?.cancel();
    final generation = ++_previewGeneration;
    setState(() => _previewingAvatarId = avatarId);
    widget.onSelected(avatarId);

    final onPreviewVoice = widget.onPreviewVoice;
    if (onPreviewVoice == null) {
      _previewTimer = Timer(
        const Duration(seconds: 2),
        () => _finishPreview(avatarId, generation),
      );
    } else {
      unawaited(_playVoicePreview(avatarId, generation, onPreviewVoice));
    }
  }

  Future<void> _playVoicePreview(
    String avatarId,
    int generation,
    Future<void> Function(String) onPreviewVoice,
  ) async {
    try {
      await onPreviewVoice(avatarId);
    } finally {
      _finishPreview(avatarId, generation);
    }
  }

  void _finishPreview(String avatarId, int generation) {
    if (mounted &&
        generation == _previewGeneration &&
        _previewingAvatarId == avatarId) {
      setState(() => _previewingAvatarId = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: widget.height,
      child: PageView.builder(
        controller: _pageController,
        itemCount: _personas.length,
        onPageChanged: (index) {
          final persona = _personas[index];
          widget.onSelected(persona.id);
        },
        itemBuilder: (context, index) {
          final persona = _personas[index];
          final isSelected = persona.id == widget.selectedAvatarId;
          final isPreviewing = persona.id == _previewingAvatarId;

          return AnimatedPadding(
            duration: const Duration(milliseconds: 220),
            padding: EdgeInsets.symmetric(
              horizontal: 8,
              vertical: isSelected ? 4 : 12,
            ),
            child: InkWell(
              borderRadius: BorderRadius.circular(24),
              onTap: () {
                _pageController.animateToPage(
                  index,
                  duration: const Duration(milliseconds: 280),
                  curve: Curves.easeOutCubic,
                );
                _triggerPreview(persona.id);
              },
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 220),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: isSelected
                      ? AppColors.surfaceSubtle
                      : AppColors.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: isSelected ? AppColors.primary : AppColors.sand,
                    width: isSelected ? 2 : 1,
                  ),
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    ConversationCompanion(
                      state: isPreviewing
                          ? ConversationState.speaking
                          : ConversationState.idle,
                      audioLevel: isPreviewing ? 0.65 : 0.0,
                      size: 72,
                      personality: CompanionPersonality.forAvatar(persona.id),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      persona.name,
                      style: Theme.of(context).textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      isPreviewing ? 'Previewing voice...' : persona.tagline,
                      textAlign: TextAlign.center,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        color: isPreviewing
                            ? AppColors.primary
                            : AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}
