import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_tokens.dart';

class SettingsDialog extends ConsumerStatefulWidget {
  const SettingsDialog({super.key});

  @override
  ConsumerState<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<SettingsDialog> {
  final _geminiKeyCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final _otpCtrl = TextEditingController();
  bool _startupEnabled = false;
  bool _hasGeminiKey = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _loadState();
  }

  Future<void> _loadState() async {
    final startup = await ref.read(nativeBridgeProvider).isStartupEnabled();
    final key = await ref.read(secureStorageProvider).getGeminiApiKey();
    if (mounted) {
      setState(() {
        _startupEnabled = startup;
        _hasGeminiKey = key != null && key.isNotEmpty;
      });
    }
  }

  @override
  void dispose() {
    _geminiKeyCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    _otpCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = ref.watch(appearanceOpacityProvider);
    User? currentUser;
    try {
      currentUser = Supabase.instance.client.auth.currentUser;
    } catch (_) {}

    return AlertDialog(
      backgroundColor: OrbitTokens.bgCard,
      title: const Text('Orbit Settings & Account'),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Windows Integration', style: TextStyle(fontWeight: FontWeight.w600)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Start automatically with Windows'),
                value: _startupEnabled,
                onChanged: (v) async {
                  await ref.read(nativeBridgeProvider).setStartupEnabled(v);
                  setState(() => _startupEnabled = v);
                },
              ),
              const Text('Dashboard Opacity', style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary)),
              Slider(
                value: opacity,
                min: 0.6,
                max: 1.0,
                onChanged: (v) => ref.read(appearanceOpacityProvider.notifier).setOpacity(v),
              ),
              const Divider(color: OrbitTokens.borderSubtle),
              const Text('Gemini API Key (Windows Credential Manager)', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Text(
                _hasGeminiKey ? 'Status: Key stored securely' : 'Status: No key configured',
                style: const TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _geminiKeyCtrl,
                      obscureText: true,
                      decoration: const InputDecoration(hintText: 'Paste Gemini API key...', isDense: true),
                    ),
                  ),
                  const SizedBox(width: 8),
                  FilledButton(
                    onPressed: () async {
                      final key = _geminiKeyCtrl.text.trim();
                      if (key.isEmpty) return;
                      final ok = await ref.read(geminiServiceProvider).validateApiKey(key);
                      if (ok) {
                        await ref.read(secureStorageProvider).setGeminiApiKey(key);
                        _geminiKeyCtrl.clear();
                        setState(() {
                          _hasGeminiKey = true;
                          _statusMessage = 'Gemini key validated and saved securely.';
                        });
                      } else {
                        setState(() => _statusMessage = 'Gemini key validation failed.');
                      }
                    },
                    child: const Text('Save'),
                  ),
                  if (_hasGeminiKey) ...[
                    const SizedBox(width: 6),
                    TextButton(
                      onPressed: () async {
                        await ref.read(secureStorageProvider).deleteGeminiApiKey();
                        setState(() {
                          _hasGeminiKey = false;
                          _statusMessage = 'Gemini key removed.';
                        });
                      },
                      child: const Text('Remove'),
                    ),
                  ],
                ],
              ),
              const Divider(color: OrbitTokens.borderSubtle, height: 24),
              const Text('Cloud Account (Supabase Auth)', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              if (currentUser != null) ...[
                Text('Signed in as ${currentUser.email ?? currentUser.id}'),
                const SizedBox(height: 8),
                OutlinedButton(
                  onPressed: () async {
                    await Supabase.instance.client.auth.signOut();
                    setState(() => _statusMessage = 'Signed out.');
                  },
                  child: const Text('Sign Out'),
                ),
              ] else ...[
                TextField(
                  controller: _emailCtrl,
                  decoration: const InputDecoration(hintText: 'Email', isDense: true),
                ),
                const SizedBox(height: 6),
                TextField(
                  controller: _passwordCtrl,
                  obscureText: true,
                  decoration: const InputDecoration(hintText: 'Password', isDense: true),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    FilledButton(
                      onPressed: () async {
                        try {
                          await Supabase.instance.client.auth.signInWithPassword(
                            email: _emailCtrl.text.trim(),
                            password: _passwordCtrl.text,
                          );
                          await ref.read(syncProvider.notifier).syncNow();
                          if (mounted) setState(() => _statusMessage = 'Signed in and synced.');
                        } catch (e) {
                          if (mounted) setState(() => _statusMessage = 'Sign-in error: $e');
                        }
                      },
                      child: const Text('Sign In'),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton(
                      onPressed: () async {
                        try {
                          await Supabase.instance.client.auth.signUp(
                            email: _emailCtrl.text.trim(),
                            password: _passwordCtrl.text,
                          );
                          if (mounted) setState(() => _statusMessage = 'OTP sent to email.');
                        } catch (e) {
                          if (mounted) setState(() => _statusMessage = 'Sign-up error: $e');
                        }
                      },
                      child: const Text('Sign Up (OTP)'),
                    ),
                  ],
                ),
              ],
              if (_statusMessage != null) ...[
                const SizedBox(height: 10),
                Text(_statusMessage!, style: const TextStyle(fontSize: 12, color: OrbitTokens.accentPrimary)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Close'),
        ),
      ],
    );
  }
}
