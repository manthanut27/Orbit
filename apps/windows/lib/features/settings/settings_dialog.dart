import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/hotkey_service.dart';
import '../../platform/windows/windows_native_bridge.dart';

class SettingsDialog extends ConsumerStatefulWidget {
  const SettingsDialog({super.key});

  @override
  ConsumerState<SettingsDialog> createState() => _SettingsDialogState();
}

class _SettingsDialogState extends ConsumerState<SettingsDialog> {
  final _geminiKeyCtrl = TextEditingController();
  final _emailCtrl = TextEditingController();
  final _passwordCtrl = TextEditingController();
  final Map<String, TextEditingController> _hotkeyCtrls = {};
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

  TextEditingController _ctrlForHotkey(HotkeyBindingState binding) {
    return _hotkeyCtrls.putIfAbsent(
      binding.id,
      () => TextEditingController(text: binding.shortcut),
    );
  }

  @override
  void dispose() {
    _geminiKeyCtrl.dispose();
    _emailCtrl.dispose();
    _passwordCtrl.dispose();
    for (final ctrl in _hotkeyCtrls.values) {
      ctrl.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final opacity = ref.watch(appearanceOpacityProvider);
    final a11y = ref.watch(accessibilityOverridesProvider);
    final hotkeys = ref.watch(hotkeyProfilesProvider);
    final voiceHotkeys = ref.watch(voiceHotkeyStatusProvider);
    final snapPresets = ref.watch(windowSnapPresetsProvider);

    User? currentUser;
    try {
      currentUser = Supabase.instance.client.auth.currentUser;
    } catch (_) {}

    return AlertDialog(
      backgroundColor: OrbitTokens.bgCard,
      title: const Text('Orbit Settings & Account'),
      content: SizedBox(
        width: 500,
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
              const Text('Accessibility Sync', style: TextStyle(fontWeight: FontWeight.w600)),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('High-Contrast Mode'),
                subtitle: const Text('Solid obsidian surface, crisp borders, zero blur'),
                value: a11y.highContrast,
                onChanged: (v) =>
                    ref.read(accessibilityOverridesProvider.notifier).setHighContrast(v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Reduced Motion'),
                subtitle: const Text('0ms transitions & paused Floating Paths backdrop'),
                value: a11y.reducedMotion,
                onChanged: (v) =>
                    ref.read(accessibilityOverridesProvider.notifier).setReducedMotion(v),
              ),
              const Divider(color: OrbitTokens.borderSubtle),
              const Text(
                'Voice Hotkey (Copilot Key)',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 6),
              _VoiceHotkeyStatusRow(
                label: 'Win + Shift + F23 (Copilot Key)',
                status: voiceHotkeys.copilotStatus,
              ),
              const SizedBox(height: 4),
              _VoiceHotkeyStatusRow(
                label: 'Ctrl + Alt + Space (Fallback)',
                status: voiceHotkeys.fallbackStatus,
              ),
              if (voiceHotkeys.copilotHeldBySystem) ...[
                const SizedBox(height: 6),
                const Text(
                  'Windows is holding Win + Shift + F23. Remap the Copilot key in Windows Settings or use Ctrl + Alt + Space.',
                  style: TextStyle(
                    fontSize: 11,
                    color: OrbitTokens.statusPaused,
                  ),
                ),
              ],
              const Divider(color: OrbitTokens.borderSubtle),
              const Text('Global Hotkey Profiles', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              for (final binding in hotkeys) ...[
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Text(binding.label, style: const TextStyle(fontSize: 12)),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextField(
                        key: ValueKey('hotkey-input-${binding.id}'),
                        controller: _ctrlForHotkey(binding),
                        decoration: const InputDecoration(
                          isDense: true,
                          hintText: 'e.g. Ctrl+Space',
                        ),
                      ),
                    ),
                    const SizedBox(width: 6),
                    OutlinedButton(
                      key: ValueKey('hotkey-apply-${binding.id}'),
                      onPressed: () async {
                        final res = await ref
                            .read(hotkeyProfilesProvider.notifier)
                            .updateBinding(
                              binding.id,
                              _ctrlForHotkey(binding).text,
                            );
                        if (mounted) {
                          setState(() => _statusMessage =
                              res.message ?? '${binding.label}: ${res.status.name}');
                        }
                      },
                      child: const Text('Bind', style: TextStyle(fontSize: 11)),
                    ),
                  ],
                ),
                if (binding.status == HotkeyStatus.reserved ||
                    binding.status == HotkeyStatus.conflict ||
                    binding.status == HotkeyStatus.invalid ||
                    binding.status == HotkeyStatus.error)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 6),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.error_outline,
                          size: 13,
                          color: OrbitTokens.statusError,
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            binding.message ??
                                'Hotkey ${binding.status.name}: ${binding.shortcut}',
                            style: const TextStyle(
                              fontSize: 11,
                              color: OrbitTokens.statusError,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  const SizedBox(height: 6),
              ],
              const Divider(color: OrbitTokens.borderSubtle),
              const Text('Window Snap Presets', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in snapPresets)
                    ActionChip(
                      label: Text(preset.name, style: const TextStyle(fontSize: 11)),
                      onPressed: () async {
                        final res = await ref
                            .read(nativeBridgeProvider)
                            .applyWindowSnapPreset(preset);
                        if (mounted) {
                          setState(() => _statusMessage =
                              res.status == NativeCapabilityStatus.available
                                  ? 'Applied snap preset: ${preset.name}'
                                  : 'Snap preset unavailable (${res.status.name})');
                        }
                      },
                    ),
                ],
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

class _VoiceHotkeyStatusRow extends StatelessWidget {
  final String label;
  final HotkeyStatus status;

  const _VoiceHotkeyStatusRow({
    required this.label,
    required this.status,
  });

  @override
  Widget build(BuildContext context) {
    final (tone, statusLabel) = switch (status) {
      HotkeyStatus.registered => (OrbitTokens.statusDone, 'Registered'),
      HotkeyStatus.conflict => (OrbitTokens.statusPaused, 'Conflict'),
      HotkeyStatus.error => (OrbitTokens.statusError, 'Error'),
      HotkeyStatus.unavailable => (OrbitTokens.textMuted, 'Unavailable'),
      HotkeyStatus.reserved => (OrbitTokens.statusPaused, 'Reserved'),
      HotkeyStatus.invalid => (OrbitTokens.statusError, 'Invalid'),
    };
    return Row(
      children: [
        Container(
          width: 7,
          height: 7,
          decoration: BoxDecoration(color: tone, shape: BoxShape.circle),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(label, style: const TextStyle(fontSize: 12)),
        ),
        Text(
          statusLabel,
          style: TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.w600,
            color: tone,
          ),
        ),
      ],
    );
  }
}
