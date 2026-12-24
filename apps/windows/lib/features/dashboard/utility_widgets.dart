import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/windows_native_bridge.dart';
import '../ai/action_approval_dialog.dart';
import '../ai/desktop_tools.dart';

class SystemMediaWidget extends ConsumerStatefulWidget {
  const SystemMediaWidget({super.key});

  @override
  ConsumerState<SystemMediaWidget> createState() => _SystemMediaWidgetState();
}

class _SystemMediaWidgetState extends ConsumerState<SystemMediaWidget> {
  SystemMetricsSnapshot? _metrics;
  FocusAssistState? _focusAssist;
  DisplayControlState? _displayControls;
  String? _lastScreenshotPath;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _refreshMetrics();
    _pollTimer = Timer.periodic(const Duration(seconds: 3), (_) => _refreshMetrics());
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  Future<void> _refreshMetrics() async {
    final bridge = ref.read(nativeBridgeProvider);
    final snap = await bridge.readSystemMetrics();
    final fa = await bridge.getFocusAssist();
    final disp = await bridge.getDisplayControls();
    if (mounted) {
      setState(() {
        _metrics = snap;
        _focusAssist = fa;
        _displayControls = disp;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final bridge = ref.read(nativeBridgeProvider);
    final m = _metrics;
    final fa = _focusAssist;
    final disp = _displayControls;

    final faLabel = (fa != null && fa.status == NativeCapabilityStatus.available)
        ? 'Focus Assist: ${fa.mode.name}'
        : 'Focus Assist: Unavailable';

    final brightnessLabel = (disp != null && disp.brightnessAvailable && disp.brightnessPercent != null)
        ? 'Brightness: ${disp.brightnessPercent}%'
        : 'Brightness: Not supported on this display';

    final nightLightLabel = (disp != null && disp.nightLightAvailable && disp.nightLightEnabled != null)
        ? 'Night Light: ${disp.nightLightEnabled! ? 'On' : 'Off'}'
        : 'Night Light: Unavailable';

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            'CPU: ${m?.cpuPercent != null ? '${m!.cpuPercent!.toStringAsFixed(1)}%' : 'Sampling...'}',
            style: OrbitTokens.tabularStyle(fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            'RAM: ${m?.ramUsedGb != null ? '${m!.ramUsedGb!.toStringAsFixed(1)} / ${m.ramTotalGb!.toStringAsFixed(1)} GB (${m.ramPercent?.toStringAsFixed(0)}%)' : 'Unavailable'}',
            style: OrbitTokens.tabularStyle(fontSize: 13),
          ),
          const SizedBox(height: 4),
          Text(
            'GPU / Temp: ${m?.gpuAvailable == true ? '${m!.gpuPercent}%' : 'Unavailable on this driver'}',
            style: OrbitTokens.tabularStyle(fontSize: 12, color: OrbitTokens.textSecondary),
          ),
          const Divider(height: 14, color: OrbitTokens.borderSubtle),
          Text(
            faLabel,
            style: const TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
          ),
          const SizedBox(height: 2),
          Text(
            brightnessLabel,
            style: const TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
          ),
          const SizedBox(height: 2),
          Text(
            nightLightLabel,
            style: const TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
          ),
          const Divider(height: 14, color: OrbitTokens.borderSubtle),
          const Text('Media Controls', style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary)),
          const SizedBox(height: 4),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              IconButton(
                tooltip: 'Previous',
                icon: const Icon(Icons.skip_previous),
                onPressed: () => bridge.sendMediaAction(MediaControlAction.previous),
              ),
              IconButton.filled(
                tooltip: 'Play / Pause',
                icon: const Icon(Icons.play_arrow),
                onPressed: () => bridge.sendMediaAction(MediaControlAction.playPause),
              ),
              IconButton(
                tooltip: 'Next',
                icon: const Icon(Icons.skip_next),
                onPressed: () => bridge.sendMediaAction(MediaControlAction.next),
              ),
              IconButton(
                tooltip: 'Mute',
                icon: const Icon(Icons.volume_off),
                onPressed: () => bridge.sendMediaAction(MediaControlAction.mute),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.camera_alt_outlined, size: 16),
              label: const Text('Capture Screenshot'),
              onPressed: () async {
                final path = await bridge.captureScreenshot();
                if (mounted) setState(() => _lastScreenshotPath = path);
              },
            ),
          ),
          if (_lastScreenshotPath != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'Saved locally: $_lastScreenshotPath',
                style: const TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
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
                            decoration: const InputDecoration(hintText: 'Label', isDense: true),
                          ),
                        ),
                        const SizedBox(width: 4),
                        Expanded(
                          child: TextField(
                            controller: _targetCtrl,
                            decoration: const InputDecoration(hintText: 'https://...', isDense: true),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.add, size: 16),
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
                    Expanded(
                      child: ListView.builder(
                        itemCount: shortcuts.length,
                        itemBuilder: (_, i) {
                          final s = shortcuts[i];
                          return ListTile(
                            dense: true,
                            contentPadding: EdgeInsets.zero,
                            title: Text((s['label'] as String?) ?? ''),
                            subtitle: Text((s['target'] as String?) ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                            trailing: const Icon(Icons.open_in_new, size: 15),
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
                        const Text('Local only (never synced)', style: TextStyle(fontSize: 11, color: OrbitTokens.textSecondary)),
                        TextButton(
                          onPressed: () => ref.read(clipboardHistoryProvider.notifier).clear(),
                          child: const Text('Clear', style: TextStyle(fontSize: 11)),
                        ),
                      ],
                    ),
                    Expanded(
                      child: clipboard.isEmpty
                          ? const Center(child: Text('No clipboard items captured.', style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary)))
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
                                    style: const TextStyle(fontSize: 12),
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

class _AiCompanionWidgetState extends ConsumerState<AiCompanionWidget> {
  final _promptCtrl = TextEditingController();
  final List<String> _messages = [];
  bool _loading = false;

  @override
  void dispose() {
    _promptCtrl.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    final text = _promptCtrl.text.trim();
    if (text.isEmpty || _loading) return;
    _promptCtrl.clear();
    setState(() {
      _messages.add('You: $text');
      _loading = true;
    });

    try {
      final res = await ref.read(geminiServiceProvider).sendPrompt(text);
      if (res.text.isNotEmpty) {
        setState(() => _messages.add('Orbit: ${res.text}'));
      }
      if (res.proposedAction != null && mounted) {
        final approved = await ActionApprovalDialog.requestApproval(context, res.proposedAction!);
        final executor = DesktopActionExecutor(
          native: ref.read(nativeBridgeProvider),
          api: ref.read(apiClientProvider),
          onCreateTask: (title, priority) async {
            ref.read(tasksProvider.notifier).addTask(title, priority: priority);
          },
          onUpdateTask: (args) async {},
        );
        final execResult = await executor.executeApproved(res.proposedAction!, userApproved: approved);
        if (mounted) {
          setState(() => _messages.add('Action: ${execResult.message}'));
        }
      }
    } catch (e) {
      if (mounted) setState(() => _messages.add('Error: $e'));
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Expanded(
          child: _messages.isEmpty
              ? const Center(
                  child: Text(
                    'Ask Orbit AI anything.\nDesktop actions always ask for approval.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
                  ),
                )
              : ListView.builder(
                  itemCount: _messages.length,
                  itemBuilder: (_, i) => Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Text(_messages[i], style: const TextStyle(fontSize: 12)),
                  ),
                ),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _promptCtrl,
                decoration: const InputDecoration(hintText: 'Ask Gemini...', isDense: true),
                onSubmitted: (_) => _send(),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              icon: _loading
                  ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send, size: 16),
              onPressed: _loading ? null : _send,
            ),
          ],
        ),
      ],
    );
  }
}
