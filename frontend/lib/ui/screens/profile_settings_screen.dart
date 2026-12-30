import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../state/app_state.dart';
import '../widgets/ai_avatar_widget.dart';
import 'onboarding_screen.dart';

class ProfileSettingsScreen extends StatefulWidget {
  const ProfileSettingsScreen({super.key});

  @override
  State<ProfileSettingsScreen> createState() => _ProfileSettingsScreenState();
}

class _ProfileSettingsScreenState extends State<ProfileSettingsScreen> {
  late String _proficiencyLevel;
  late String _feedbackPreference;
  late String _selectedAvatarId;

  @override
  void initState() {
    super.initState();
    final learner = context.read<AppState>().learner;
    _proficiencyLevel = learner?.proficiencyLevel ?? 'intermediate';
    _feedbackPreference = learner?.feedbackPreference ?? 'balanced';
    _selectedAvatarId = learner?.selectedAvatarId ?? 'avatar_1';
  }

  Future<void> _save() async {
    await context.read<AppState>().updateProfile({
      'proficiencyLevel': _proficiencyLevel,
      'feedbackPreference': _feedbackPreference,
      'selectedAvatarId': _selectedAvatarId,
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
          'You will need to set up your profile again to continue.',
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Backup failed: $e')),
      );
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
        _proficiencyLevel = refreshed?.proficiencyLevel ?? _proficiencyLevel;
        _feedbackPreference =
            refreshed?.feedbackPreference ?? _feedbackPreference;
        _selectedAvatarId = refreshed?.selectedAvatarId ?? _selectedAvatarId;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Restored backup from Google Drive')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Restore failed: $e')),
      );
    }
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
      appBar: AppBar(title: const Text('Profile & Preferences')),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          if (learner != null) ...[
            ListTile(title: const Text('Name'), subtitle: Text(learner.name)),
            ListTile(
              title: const Text('Native Language'),
              subtitle: Text(learner.nativeLanguage),
            ),
            const Divider(),
          ],
          const SizedBox(height: 12),
          Text(
            'AI Coach Avatar',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            children: AiAvatarWidget.avatars.entries.map((entry) {
              final isSelected = _selectedAvatarId == entry.key;
              return ChoiceChip(
                avatar: Icon(entry.value.icon, size: 18),
                label: Text(entry.value.name),
                selected: isSelected,
                onSelected: (_) =>
                    setState(() => _selectedAvatarId = entry.key),
              );
            }).toList(),
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            initialValue: _proficiencyLevel,
            decoration: const InputDecoration(labelText: 'Proficiency Level'),
            items: const [
              DropdownMenuItem(value: 'beginner', child: Text('Beginner')),
              DropdownMenuItem(value: 'elementary', child: Text('Elementary')),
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
          const SizedBox(height: 12),
          DropdownButtonFormField<String>(
            initialValue: _feedbackPreference,
            decoration: const InputDecoration(labelText: 'Feedback Preference'),
            items: const [
              DropdownMenuItem(value: 'minimal', child: Text('Minimal')),
              DropdownMenuItem(value: 'balanced', child: Text('Balanced')),
              DropdownMenuItem(value: 'detailed', child: Text('Detailed')),
            ],
            onChanged: (v) =>
                setState(() => _feedbackPreference = v ?? 'balanced'),
          ),
          const SizedBox(height: 24),
          FilledButton(
            onPressed: appState.isLoading ? null : _save,
            child: const Text('Save Changes'),
          ),
          const SizedBox(height: 24),
          const Divider(),
          const SizedBox(height: 12),
          Text(
            'Google Drive Backup',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 4),
          Text(
            appState.googleAccountEmail != null
                ? 'Signed in as ${appState.googleAccountEmail}'
                : 'Back up your profile, history, and recaps privately to your own Google Drive.',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          const SizedBox(height: 4),
          Text(
            appState.lastBackupAt != null
                ? 'Last backed up: ${_formatTimestamp(appState.lastBackupAt!)}'
                : 'Last backed up: Never',
            style: Theme.of(context).textTheme.bodySmall,
          ),
          if (appState.driveErrorMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              appState.driveErrorMessage!,
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.error,
              ),
            ),
          ] else if (appState.driveStatusMessage != null) ...[
            const SizedBox(height: 8),
            Text(
              appState.driveStatusMessage!,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ],
          const SizedBox(height: 12),
          if (appState.isSyncingDrive)
            const Padding(
              padding: EdgeInsets.only(bottom: 12),
              child: LinearProgressIndicator(),
            ),
          if (!appState.isDriveConnected)
            OutlinedButton.icon(
              onPressed: appState.isSyncingDrive ? null : _connectDrive,
              icon: const Icon(Icons.cloud_outlined),
              label: const Text('Sign in with Google / Connect Drive Backup'),
            ),
          const SizedBox(height: 8),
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
                  onPressed:
                      appState.isSyncingDrive ? null : _restoreFromDrive,
                  icon: const Icon(Icons.restore),
                  label: const Text('Restore'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 24),
          OutlinedButton.icon(
            onPressed: appState.isLoading ? null : _logout,
            icon: const Icon(Icons.logout),
            label: const Text('Log out'),
          ),
        ],
      ),
    );
  }
}
