import 'dart:async';

import 'package:flutter/material.dart';
import 'package:just_audio/just_audio.dart';
import 'package:provider/provider.dart';

import '../../core/theme/app_colors.dart';
import '../../state/app_state.dart';
import '../widgets/interactive_avatar_picker.dart';
import 'onboarding_screen.dart';

/// Refreshed Material 3 Settings screen organized into 4 sections (Phase 4):
/// 1. Learner Profile
/// 2. AI Coach & Avatar (reusing [InteractiveAvatarPicker])
/// 3. Backup & Account
/// 4. App & Legal
class ProfileSettingsScreen extends StatefulWidget {
  const ProfileSettingsScreen({super.key});

  @override
  State<ProfileSettingsScreen> createState() => _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends State<ProfileSettingsScreen> {
  static const List<String> _suggestedInterests = [
    'Travel',
    'Technology',
    'Movies',
    'Career',
    'Food',
    'Sports',
    'Daily Life',
    'Books',
  ];

  late final TextEditingController _nameCtrl;
  late String _proficiencyLevel;
  late String _feedbackPreference;
  late String _selectedAvatarId;
  late Set<String> _selectedInterests;
  final AudioPlayer _previewPlayer = AudioPlayer();

  @override
  void initState() {
    super.initState();
    final learner = context.read<AppState>().learner;
    _nameCtrl = TextEditingController(text: learner?.name ?? '');
    _proficiencyLevel = learner?.proficiencyLevel ?? 'intermediate';
    _feedbackPreference = learner?.feedbackPreference ?? 'balanced';
    _selectedAvatarId = learner?.selectedAvatarId ?? 'avatar_1';
    _selectedInterests = Set<String>.from(learner?.interests ?? const []);
  }

  @override
  void dispose() {
    unawaited(_previewPlayer.dispose());
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _previewAvatarVoice(String avatarId) async {
    try {
      await _previewPlayer.stop();
      await _previewPlayer.setAsset('assets/voice_previews/$avatarId.wav');
      await _previewPlayer.play();
    } on PlayerException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Voice preview unavailable: ${error.message}')),
      );
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Name cannot be empty')));
      return;
    }
    await context.read<AppState>().updateProfile({
      'name': name,
      'proficiencyLevel': _proficiencyLevel,
      'feedbackPreference': _feedbackPreference,
      'selectedAvatarId': _selectedAvatarId,
      'interests': _selectedInterests.toList(),
    });
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('Profile updated')));
    Navigator.of(context).pop();
  }

  Future<void> _logout() async {
    final shouldLogout = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Log out?'),
        content: const Text(
          'This will clear your local profile and sign you out. Make sure you have backed up to Google Drive first.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Log out'),
          ),
        ],
      ),
    );
    if (shouldLogout != true || !mounted) return;

    try {
      await context.read<AppState>().logout();
      if (!mounted) return;
      Navigator.of(context).pushAndRemoveUntil(
        MaterialPageRoute<void>(builder: (_) => const OnboardingScreen()),
        (_) => false,
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Could not log out: $e')));
    }
  }

  Future<void> _connectDrive() async {
    try {
      await context.read<AppState>().connectDriveBackup();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Google Drive backup connected')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not connect Google Drive: $e')),
      );
    }
  }

  Future<void> _backupNow() async {
    try {
      final manifest = await context.read<AppState>().backupNow();
      if (!mounted || manifest == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Backup saved to Google Drive')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Backup failed: $e')));
    }
  }

  Future<void> _restoreFromDrive() async {
    final appState = context.read<AppState>();
    try {
      final remote = await appState.checkRemoteBackup();
      if (!mounted) return;
      if (remote == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No TalkingBud backup found in Google Drive.'),
          ),
        );
        return;
      }

      final localLastBackup = appState.lastBackupAt;
      final remoteExported = remote.manifest.exportedAt;
      final localIsNewer =
          localLastBackup != null && localLastBackup.isAfter(remoteExported);

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(
            localIsNewer
                ? 'Local data may be newer'
                : 'Restore from Google Drive?',
          ),
          content: Text(
            'Remote backup date: ${_formatTimestamp(remoteExported)}\n'
            '${localIsNewer ? 'Your last local backup is newer than this Drive snapshot. Restoring will replace your current local data.' : 'This will replace your local profile, history, and progress with the Drive backup.'}',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Restore'),
            ),
          ],
        ),
      );
      if (confirmed != true || !mounted) return;

      await appState.restoreFromDrive();
      if (!mounted) return;
      final refreshed = appState.learner;
      setState(() {
        _nameCtrl.text = refreshed?.name ?? _nameCtrl.text;
        _proficiencyLevel = refreshed?.proficiencyLevel ?? _proficiencyLevel;
        _feedbackPreference =
            refreshed?.feedbackPreference ?? _feedbackPreference;
        _selectedAvatarId = refreshed?.selectedAvatarId ?? _selectedAvatarId;
        _selectedInterests = Set<String>.from(
          refreshed?.interests ?? _selectedInterests,
        );
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Restored backup from Google Drive')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text('Restore failed: $e')));
    }
  }

  void _showLegalNotice(String title, String body) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SingleChildScrollView(child: Text(body)),
        actions: [
          FilledButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Close'),
          ),
        ],
      ),
    );
  }

  String _formatTimestamp(DateTime dt) {
    final local = dt.toLocal();
    final month = local.month.toString().padLeft(2, '0');
    final day = local.day.toString().padLeft(2, '0');
    final hour = local.hour.toString().padLeft(2, '0');
    final minute = local.minute.toString().padLeft(2, '0');
    return '${local.year}-$month-$day $hour:$minute';
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final learner = appState.learner;

    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          // 1. Learner Profile
          _SettingsSectionCard(
            title: 'Learner Profile',
            icon: Icons.person_outline,
            children: [
              TextField(
                controller: _nameCtrl,
                decoration: const InputDecoration(labelText: 'Name'),
              ),
              if (learner != null) ...[
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  title: const Text('Native Language'),
                  trailing: Text(
                    learner.nativeLanguage,
                    style: Theme.of(context).textTheme.bodyMedium
                        ?.copyWith(color: AppColors.textSecondary),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: _proficiencyLevel,
                decoration: const InputDecoration(
                  labelText: 'Proficiency Level',
                ),
                items: const [
                  DropdownMenuItem(value: 'beginner', child: Text('Beginner')),
                  DropdownMenuItem(
                    value: 'elementary',
                    child: Text('Elementary'),
                  ),
                  DropdownMenuItem(
                    value: 'intermediate',
                    child: Text('Intermediate'),
                  ),
                  DropdownMenuItem(
                    value: 'upper_intermediate',
                    child: Text('Upper Intermediate'),
                  ),
                ],
                onChanged: (v) =>
                    setState(() => _proficiencyLevel = v ?? 'intermediate'),
              ),
              const SizedBox(height: 16),
              Text('Interests', style: Theme.of(context).textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: _suggestedInterests.map((interest) {
                  final selected = _selectedInterests.contains(interest);
                  return FilterChip(
                    label: Text(interest),
                    selected: selected,
                    onSelected: (value) {
                      setState(() {
                        if (value) {
                          _selectedInterests.add(interest);
                        } else {
                          _selectedInterests.remove(interest);
                        }
                      });
                    },
                  );
                }).toList(),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 2. AI Coach & Avatar
          _SettingsSectionCard(
            title: 'AI Coach & Avatar',
            icon: Icons.record_voice_over_outlined,
            children: [
              InteractiveAvatarPicker(
                selectedAvatarId: _selectedAvatarId,
                height: 228,
                onSelected: (id) => setState(() => _selectedAvatarId = id),
                onPreviewVoice: _previewAvatarVoice,
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _feedbackPreference,
                decoration: const InputDecoration(
                  labelText: 'Feedback Preference',
                ),
                items: const [
                  DropdownMenuItem(value: 'minimal', child: Text('Minimal')),
                  DropdownMenuItem(value: 'balanced', child: Text('Balanced')),
                  DropdownMenuItem(value: 'detailed', child: Text('Detailed')),
                ],
                onChanged: (v) =>
                    setState(() => _feedbackPreference = v ?? 'balanced'),
              ),
            ],
          ),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: appState.isLoading ? null : _save,
            style: FilledButton.styleFrom(
              padding: const EdgeInsets.symmetric(vertical: 14),
            ),
            child: const Text('Save Changes'),
          ),
          const SizedBox(height: 20),

          // 3. Backup & Account
          _SettingsSectionCard(
            title: 'Backup & Account',
            icon: Icons.cloud_outlined,
            children: [
              Text(
                appState.googleAccountEmail != null
                    ? 'Connected as ${appState.googleAccountEmail}'
                    : 'Not connected to Google Drive yet.',
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 4),
              Text(
                appState.lastBackupAt != null
                    ? 'Last backed up: ${_formatTimestamp(appState.lastBackupAt!)}'
                    : 'Last backed up: Never',
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: AppColors.textSecondary),
              ),
              if (appState.driveErrorMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  appState.driveErrorMessage!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: Theme.of(context).colorScheme.error),
                ),
              ] else if (appState.driveStatusMessage != null) ...[
                const SizedBox(height: 8),
                Text(
                  appState.driveStatusMessage!,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: AppColors.textSecondary),
                ),
              ],
              const SizedBox(height: 12),
              if (appState.isSyncingDrive)
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: LinearProgressIndicator(),
                ),
              if (!appState.isDriveConnected) ...[
                OutlinedButton.icon(
                  onPressed: appState.isSyncingDrive ? null : _connectDrive,
                  icon: const Icon(Icons.cloud_outlined),
                  label: const Text('Connect Google Drive'),
                ),
                const SizedBox(height: 8),
              ],
              Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: appState.isSyncingDrive ? null : _backupNow,
                      icon: const Icon(Icons.backup_outlined),
                      label: const Text('Back up now'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: appState.isSyncingDrive
                          ? null
                          : _restoreFromDrive,
                      icon: const Icon(Icons.restore),
                      label: const Text('Restore'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: appState.isLoading ? null : _logout,
                icon: const Icon(Icons.logout),
                label: const Text('Disconnect / Log out'),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // 4. App & Legal
          _SettingsSectionCard(
            title: 'App & Legal',
            icon: Icons.info_outline,
            children: [
              const ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text('App Version'),
                trailing: Text('1.0.0+1'),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Privacy Policy'),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () => _showLegalNotice(
                  'Privacy Policy',
                  'TalkingBud stores your profile, session summaries, coaching '
                      'moments, recaps, and progress locally on your device in SQLite. '
                      'If you opt in to Google Drive backup, snapshots are saved '
                      'privately in your own Google Drive appDataFolder. Raw audio '
                      'and full conversation transcripts are never saved or uploaded.',
                ),
              ),
              ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: const Text('Terms & Conditions'),
                trailing: const Icon(Icons.chevron_right, size: 18),
                onTap: () => _showLegalNotice(
                  'Terms & Conditions',
                  'TalkingBud is provided as a beta English speaking practice '
                      'tool. Live AI conversations are subject to daily session '
                      'rate limits enforced per account.',
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SettingsSectionCard extends StatelessWidget {
  const _SettingsSectionCard({
    required this.title,
    required this.icon,
    required this.children,
  });

  final String title;
  final IconData icon;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: BorderSide(color: AppColors.sand.withValues(alpha: 0.9)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, size: 18, color: AppColors.primary),
                const SizedBox(width: 8),
                Text(
                  title,
                  style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            ...children,
          ],
        ),
      ),
    );
  }
}
