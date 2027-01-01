import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_tokens.dart';
import '../ai/action_approval_dialog.dart';
import '../ai/desktop_tools.dart';
import '../ai/gemini_service.dart';
import '../ambient_audio/ambient_mixer_widget.dart';
import '../voice/gemini_audio_service.dart';
import '../voice/voice_control_sheet.dart';
import '../voice/voice_controller.dart';

class SystemMediaWidget extends ConsumerWidget {
  const SystemMediaWidget({super.key});

  Color _loadColor(double? fraction, Color fallback) {
    if (fraction == null) return OrbitTokens.textMuted;
    if (fraction >= 0.85) return OrbitTokens.statusError;
    if (fraction >= 0.65) return OrbitTokens.statusPaused;
    return fallback;
  }

  Widget _metricTile({
    required IconData icon,
    required String label,
    required String valueText,
    double? fraction,
    Color barColor = OrbitTokens.accentPrimary,
    bool muted = false,
  }) {
    final activeColor = muted ? OrbitTokens.textMuted : _loadColor(fraction, barColor);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: OrbitTokens.bgScrim,
        borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
        border: Border.all(color: OrbitTokens.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 13, color: activeColor),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: OrbitTokens.textSecondary,
                ),
              ),
              const Spacer(),
              Flexible(
                child: Text(
                  valueText,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: OrbitTokens.tabularStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: muted ? OrbitTokens.textMuted : OrbitTokens.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ClipRRect(
            borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
            child: LinearProgressIndicator(
              value: fraction?.clamp(0.0, 1.0) ?? 0.0,
              minHeight: 5,
              backgroundColor: OrbitTokens.borderHairline,
              valueColor: AlwaysStoppedAnimation<Color>(activeColor),
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final m = ref.watch(systemMetricsProvider).value;

    return RepaintBoundary(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _metricTile(
            icon: Icons.memory_outlined,
            label: 'CPU',
            valueText: m?.cpuPercent != null ? '${m!.cpuPercent!.toStringAsFixed(1)}%' : 'Sampling...',
            fraction: m?.cpuPercent != null ? m!.cpuPercent! / 100.0 : null,
            barColor: OrbitTokens.accentPrimary,
            muted: m?.cpuPercent == null,
          ),
          _metricTile(
            icon: Icons.storage_outlined,
            label: 'RAM',
            valueText: m?.ramUsedGb != null
                ? '${m!.ramUsedGb!.toStringAsFixed(1)} / ${m.ramTotalGb!.toStringAsFixed(1)} GB (${m.ramPercent?.toStringAsFixed(0)}%)'
                : 'Unavailable',
            fraction: m?.ramPercent != null ? m!.ramPercent! / 100.0 : null,
            barColor: OrbitTokens.accentBright,
            muted: m?.ramUsedGb == null,
          ),
          _metricTile(
            icon: Icons.developer_board_outlined,
            label: 'GPU',
            valueText: (m?.gpuAvailable == true && m?.gpuPercent != null)
                ? '${m!.gpuPercent!.toStringAsFixed(1)}%'
                : 'Unavailable',
            fraction: (m?.gpuAvailable == true && m?.gpuPercent != null)
                ? m!.gpuPercent! / 100.0
                : null,
            barColor: OrbitTokens.statusDone,
            muted: m?.gpuAvailable != true,
          ),
        ],
      ),
    );
  }
}

class LauncherClipboardWidget extends ConsumerStatefulWidget {
  const LauncherClipboardWidget({super.key});

  @override
  ConsumerState<LauncherClipboardWidget> createState() => _LauncherClipboardWidgetState();
}

class _LauncherClipboardWidgetState extends ConsumerState<LauncherClipboardWidget> {
  final _labelCtrl = TextEditingController();
  final _targetCtrl = TextEditingController();

  @override
  void dispose() {
    _labelCtrl.dispose();
    _targetCtrl.dispose();
    super.dispose();
  }

  InputDecoration _obsidianInput(String hint) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 11, color: OrbitTokens.textMuted),
        isDense: true,
        filled: true,
        fillColor: OrbitTokens.bgScrim,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 7),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
          borderSide: const BorderSide(color: OrbitTokens.borderHairline),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
          borderSide: const BorderSide(color: OrbitTokens.borderHairline),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
          borderSide: const BorderSide(color: OrbitTokens.accentPrimary, width: 1.2),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final shortcuts = ref.watch(shortcutsProvider);
    final clipboard = ref.watch(clipboardHistoryProvider);
    final bridge = ref.read(nativeBridgeProvider);

    return DefaultTabController(
      length: 2,
      child: Column(
        children: [
          const TabBar(
            labelColor: OrbitTokens.accentPrimary,
            unselectedLabelColor: OrbitTokens.textSecondary,
            indicatorColor: OrbitTokens.accentPrimary,
            dividerColor: OrbitTokens.borderHairline,
            tabs: [
              Tab(text: 'Shortcuts'),
              Tab(text: 'Clipboard'),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                Column(
                  children: [
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _labelCtrl,
                            style: const TextStyle(fontSize: 12),
                            decoration: _obsidianInput('Label'),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: TextField(
                            controller: _targetCtrl,
                            style: const TextStyle(fontSize: 12),
                            decoration: _obsidianInput('https://...'),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.add, size: 16, color: OrbitTokens.accentPrimary),
                          onPressed: () {
                            if (_labelCtrl.text.trim().isEmpty || _targetCtrl.text.trim().isEmpty) return;
                            final target = _targetCtrl.text.trim();
                            final type = target.startsWith('http') ? 'url' : 'app';
                            ref.read(shortcutsProvider.notifier).addShortcut(type, _labelCtrl.text.trim(), target);
                            _labelCtrl.clear();
                            _targetCtrl.clear();
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Expanded(
                      child: ListView.builder(
                        itemCount: shortcuts.length,
                        itemBuilder: (_, i) {
                          final s = shortcuts[i];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text((s['label'] as String?) ?? '', style: const TextStyle(fontSize: 12)),
                            subtitle: Text(
                              (s['target'] as String?) ?? '',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 11, color: OrbitTokens.textMuted),
                            ),
                            trailing: const Icon(Icons.open_in_new, size: 14, color: OrbitTokens.accentPrimary),
                            onTap: () => bridge.launchTarget(
                              type: (s['type'] as String?) ?? 'url',
                              target: (s['target'] as String?) ?? '',
                            ),
                          );
                        },
                      ),
                    ),
                  ],
                ),
                Column(
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          'Local only (never synced)',
                          style: TextStyle(fontSize: 10, color: OrbitTokens.textMuted),
                        ),
                        TextButton(
                          onPressed: () => ref.read(clipboardHistoryProvider.notifier).clear(),
                          child: const Text('Clear', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                    Expanded(
                      child: clipboard.isEmpty
                          ? const Center(
                              child: Text(
                                'No clipboard items captured.',
                                style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
                              ),
                            )
                          : ListView.builder(
                              itemCount: clipboard.length,
                              itemBuilder: (_, i) {
                                final c = clipboard[i];
                                return ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text(
                                    (c['content'] as String?) ?? '',
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: OrbitTokens.typeMono,
                                  ),
                                  onTap: () => bridge.setClipboardText((c['content'] as String?) ?? ''),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class AiCompanionWidget extends ConsumerStatefulWidget {
  const AiCompanionWidget({super.key});

  @override
  ConsumerState<AiCompanionWidget> createState() => _AiCompanionWidgetState();
}

class _AiMessage {
  final String sender;
  final String text;
  final _AiMessageKind kind;

  const _AiMessage(this.sender, this.text, this.kind);
}

enum _AiMessageKind { user, assistant, success, error, denied }

class _AiCompanionWidgetState extends ConsumerState<AiCompanionWidget> {
  final _promptCtrl = TextEditingController();
  final _scrollCtrl = ScrollController();
  final List<_AiMessage> _messages = [];
  late final VoiceController _voiceCtrl;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _voiceCtrl = VoiceController(
      captureClient: const MethodChannelAudioCaptureClient(),
      audioService: GeminiAudioService(),
    )..addListener(_onVoiceStateChanged);
  }

  void _onVoiceStateChanged() {
    if (!mounted) return;
    setState(() {});
  }

  @override
  void dispose() {
    _voiceCtrl.removeListener(_onVoiceStateChanged);
    if (_voiceCtrl.isListening) {
      _voiceCtrl.cancel();
    }
    _voiceCtrl.dispose();
    _promptCtrl.dispose();
    _scrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _toggleVoice() async {
    if (_loading || _voiceCtrl.state == VoiceControlUiState.transcribing) return;

    if (_voiceCtrl.isListening) {
      final apiKey = await ref.read(secureStorageProvider).getGeminiApiKey();
      if (apiKey == null || apiKey.trim().isEmpty) {
        await _voiceCtrl.cancel();
        if (mounted) {
          _appendMessage(const _AiMessage(
            'Voice',
            'Add your Gemini API key in Settings to use voice commands.',
            _AiMessageKind.error,
          ));
        }
        return;
      }
      await _voiceCtrl.stopAndTranscribe(apiKey: apiKey.trim());
      if (!mounted) return;
      if (_voiceCtrl.state == VoiceControlUiState.review &&
          _voiceCtrl.transcript.isNotEmpty) {
        final spoken = _voiceCtrl.transcript;
        _voiceCtrl.reset();
        _promptCtrl.text = spoken;
        await _send();
      } else if (_voiceCtrl.errorMessage != null) {
        _appendMessage(_AiMessage('Voice', _voiceCtrl.errorMessage!, _AiMessageKind.error));
      }
      return;
    }

    final ok = await _voiceCtrl.startListening();
    if (!ok && mounted && _voiceCtrl.errorMessage != null) {
      _appendMessage(_AiMessage('Voice', _voiceCtrl.errorMessage!, _AiMessageKind.error));
    }
  }

  void _appendMessage(_AiMessage msg) {
    setState(() => _messages.add(msg));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_scrollCtrl.hasClients) {
        _scrollCtrl.animateTo(
          _scrollCtrl.position.maxScrollExtent,
          duration: OrbitTokens.motionFast,
          curve: OrbitTokens.curveStandard,
        );
      }
    });
  }

  Future<void> _send() async {
    final text = _promptCtrl.text.trim();
    if (text.isEmpty || _loading) return;
    _promptCtrl.clear();
    _appendMessage(_AiMessage('You', text, _AiMessageKind.user));
    setState(() => _loading = true);

    try {
      final res = await ref.read(geminiServiceProvider).sendPrompt(text);
      if (res.text.isNotEmpty) {
        _appendMessage(_AiMessage('Orbit', res.text, _AiMessageKind.assistant));
      }
      if (res.proposedAction != null && mounted) {
        final approved = await ActionApprovalDialog.requestApproval(context, res.proposedAction!);
        final executor = DesktopActionExecutor(
          native: ref.read(nativeBridgeProvider),
          api: ref.read(apiClientProvider),
          onCreateTask: (title, priority) async {
            ref.read(tasksProvider.notifier).addTask(title, priority: priority);
          },
          onUpdateTask: (args) async {
            final taskId = args['id'] as String?;
            if (taskId == null || taskId.isEmpty) {
              throw ArgumentError('update_task requires a task id.');
            }
            final tasks = ref.read(tasksProvider);
            final existing = tasks.where((t) => t['id'] == taskId).firstOrNull;
            if (existing == null) {
              throw ArgumentError('Task not found: $taskId');
            }
            ref.read(tasksProvider.notifier).toggleTask(existing);
          },
          onAmbientMixerAction: (args) async {
            final mixer = ref.read(ambientMixerProvider.notifier);
            final action = (args['action'] as String?) ?? 'toggle';
            final preset = args['preset'] as String?;
            if (preset != null && preset.isNotEmpty) {
              mixer.applyPreset(preset);
            } else if (action == 'toggle' || action == 'play' || action == 'pause') {
              mixer.toggleMaster();
            }
          },
        );
        final execResult = await executor.executeApproved(res.proposedAction!, userApproved: approved);
        if (mounted) {
          final kind = !approved
              ? _AiMessageKind.denied
              : (execResult.executed ? _AiMessageKind.success : _AiMessageKind.error);
          _appendMessage(_AiMessage('Action', execResult.message, kind));
        }
      }
    } catch (e) {
      if (mounted) {
        _appendMessage(
          _AiMessage('Error', redactApiKey('$e'), _AiMessageKind.error),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Color _bubbleBorder(_AiMessageKind kind) => switch (kind) {
        _AiMessageKind.user => OrbitTokens.borderHairline,
        _AiMessageKind.assistant => OrbitTokens.accentPrimary.withValues(alpha: 0.35),
        _AiMessageKind.success => OrbitTokens.statusDone.withValues(alpha: 0.45),
        _AiMessageKind.denied => OrbitTokens.statusPaused.withValues(alpha: 0.45),
        _AiMessageKind.error => OrbitTokens.statusError.withValues(alpha: 0.45),
      };

  Color _bubbleFill(_AiMessageKind kind) => switch (kind) {
        _AiMessageKind.user => OrbitTokens.bgElevated.withValues(alpha: 0.72),
        _AiMessageKind.assistant => OrbitTokens.accentSubtle.withValues(alpha: 0.45),
        _AiMessageKind.success => OrbitTokens.statusDone.withValues(alpha: 0.12),
        _AiMessageKind.denied => OrbitTokens.statusPaused.withValues(alpha: 0.12),
        _AiMessageKind.error => OrbitTokens.statusError.withValues(alpha: 0.12),
      };

  Color _senderColor(_AiMessageKind kind) => switch (kind) {
        _AiMessageKind.user => OrbitTokens.textSecondary,
        _AiMessageKind.assistant => OrbitTokens.accentBright,
        _AiMessageKind.success => OrbitTokens.statusDone,
        _AiMessageKind.denied => OrbitTokens.statusPaused,
        _AiMessageKind.error => OrbitTokens.statusError,
      };

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: _messages.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.verified_user_outlined, size: 18, color: OrbitTokens.accentPrimary),
                      SizedBox(height: 6),
                      Text(
                        'Ask Orbit AI anything.\nDesktop actions always ask for approval.',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  controller: _scrollCtrl,
                  itemCount: _messages.length,
                  itemBuilder: (_, i) {
                    final m = _messages[i];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: _bubbleFill(m.kind),
                        borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                        border: Border.all(color: _bubbleBorder(m.kind)),
                      ),
                      child: RichText(
                        text: TextSpan(
                          style: const TextStyle(fontSize: 13.5, color: OrbitTokens.textPrimary, height: 1.4),
                          children: [
                            TextSpan(
                              text: '${m.sender}: ',
                              style: TextStyle(
                                fontWeight: FontWeight.w600,
                                color: _senderColor(m.kind),
                              ),
                            ),
                            TextSpan(text: m.text),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _promptCtrl,
                style: const TextStyle(fontSize: 14.5, color: OrbitTokens.textPrimary),
                decoration: InputDecoration(
                  hintText: _voiceCtrl.isListening
                      ? 'Listening… tap stop to send'
                      : (_voiceCtrl.state == VoiceControlUiState.transcribing
                          ? 'Transcribing voice…'
                          : 'Ask Orbit AI…'),
                  hintStyle: const TextStyle(fontSize: 14, color: OrbitTokens.textMuted),
                  isDense: true,
                  filled: true,
                  fillColor: OrbitTokens.bgScrim,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                    borderSide: const BorderSide(color: OrbitTokens.borderHairline),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                    borderSide: const BorderSide(color: OrbitTokens.borderHairline),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                    borderSide: const BorderSide(color: OrbitTokens.accentPrimary, width: 1.2),
                  ),
                ),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filledTonal(
              tooltip: _voiceCtrl.isListening
                  ? 'Stop & send voice command'
                  : 'Speak command to Orbit AI',
              style: IconButton.styleFrom(
                backgroundColor: _voiceCtrl.isListening
                    ? OrbitTokens.statusError
                    : OrbitTokens.ledgeButtonFill,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                ),
              ),
              icon: _voiceCtrl.state == VoiceControlUiState.transcribing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                    )
                  : Icon(
                      _voiceCtrl.isListening ? Icons.stop_rounded : Icons.mic_none_rounded,
                      size: 18,
                    ),
              onPressed: _loading ? null : _toggleVoice,
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: OrbitTokens.accentPrimary,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                ),
              ),
              icon: _loading
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black),
                    )
                  : const Icon(Icons.send, size: 16),
              onPressed: _loading ? null : _send,
            ),
          ],
        ),
      ],
    );
  }
}
