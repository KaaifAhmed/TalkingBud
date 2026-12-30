import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import '../../state/app_state.dart';
import 'conversation_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key});

  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameCtrl = TextEditingController();
  final _nativeLangCtrl = TextEditingController(text: 'Urdu');
  final _interestsCtrl = TextEditingController(text: 'Travel, Technology');

  String _proficiencyLevel = 'intermediate';
  String _feedbackPreference = 'balanced';

  @override
  void dispose() {
    _nameCtrl.dispose();
    _nativeLangCtrl.dispose();
    _interestsCtrl.dispose();
    super.dispose();
  }

  Future<void> _signInAndRestore() async {
    final appState = context.read<AppState>();
    try {
      final restored = await appState.signInAndCheckRestore();
      if (!mounted) return;
      if (restored) {
        Navigator.of(context).pushReplacement(
          MaterialPageRoute<void>(builder: (_) => const ConversationScreen()),
        );
        return;
      }
      final displayName = appState.googleAccountDisplayName?.trim();
      if (displayName != null &&
          displayName.isNotEmpty &&
          _nameCtrl.text.trim().isEmpty) {
        setState(() => _nameCtrl.text = displayName);
      }
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Signed in! No previous backup found—complete your profile below.',
          ),
        ),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Google sign-in failed: $e')),
      );
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final interests = _interestsCtrl.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final appState = context.read<AppState>();
    try {
      await appState.createProfile(
        name: _nameCtrl.text.trim(),
        nativeLanguage: _nativeLangCtrl.text.trim(),
        proficiencyLevel: _proficiencyLevel,
        interests: interests,
        feedbackPreference: _feedbackPreference,
      );
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => const ConversationScreen()),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not create profile: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final appState = context.watch<AppState>();
    final isLoading = appState.isLoading || appState.isSyncingDrive;

    return Scaffold(
      appBar: AppBar(
        title: Image.asset('assets/logo-light.png', height: 28),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Set up your English speaking profile',
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: isLoading ? null : _signInAndRestore,
                  icon: const Icon(Icons.cloud_download_outlined),
                  label: Text(
                    appState.isSyncingDrive
                        ? (appState.driveStatusMessage ??
                              'Checking for your TalkingBud backup...')
                        : 'Sign in with Google & Restore Backup',
                  ),
                ),
                const SizedBox(height: 16),
                const Row(
                  children: [
                    Expanded(child: Divider()),
                    Padding(
                      padding: EdgeInsets.symmetric(horizontal: 12),
                      child: Text('or create a new profile'),
                    ),
                    Expanded(child: Divider()),
                  ],
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(labelText: 'Your Name'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _nativeLangCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Native Language'),
                  validator: (v) =>
                      (v == null || v.trim().isEmpty) ? 'Required' : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _proficiencyLevel,
                  decoration:
                      const InputDecoration(labelText: 'Proficiency Level'),
                  items: const [
                    DropdownMenuItem(value: 'beginner', child: Text('Beginner')),
                    DropdownMenuItem(
                      value: 'elementary', child: Text('Elementary')),
                    DropdownMenuItem(
                        value: 'intermediate', child: Text('Intermediate')),
                    DropdownMenuItem(
                      value: 'upper_intermediate',
                      child: Text('Upper Intermediate')),
                  ],
                  onChanged: (v) =>
                      setState(() => _proficiencyLevel = v ?? 'intermediate'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _interestsCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Interests (comma-separated)',
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: _feedbackPreference,
                  decoration:
                      const InputDecoration(labelText: 'Feedback Preference'),
                  items: const [
                    DropdownMenuItem(value: 'minimal', child: Text('Minimal')),
                    DropdownMenuItem(
                        value: 'balanced', child: Text('Balanced')),
                    DropdownMenuItem(
                        value: 'detailed', child: Text('Detailed')),
                  ],
                  onChanged: (v) =>
                      setState(() => _feedbackPreference = v ?? 'balanced'),
                ),
                const SizedBox(height: 24),
                FilledButton(
                  onPressed: isLoading ? null : _submit,
                  child: isLoading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Get Started'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
