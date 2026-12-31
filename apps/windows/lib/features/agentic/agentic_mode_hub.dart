import 'package:material_ui/material_ui.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/windows_native_bridge.dart';

enum WorkflowStepState {
  pending,
  working,
  awaitingApproval,
  done,
  failed,
  skipped,
}

class AgenticWorkflowStep {
  final String id;
  final String title;
  final WorkflowStepState state;

  const AgenticWorkflowStep({
    required this.id,
    required this.title,
    this.state = WorkflowStepState.pending,
  });
}

class AgenticWorkflow {
  final String id;
  final String name;
  final List<AgenticWorkflowStep> steps;

  const AgenticWorkflow({
    required this.id,
    required this.name,
    required this.steps,
  });
}

OrbitStatusTone toneForAgenticState(AgenticTaskState state) {
  return switch (state) {
    AgenticTaskState.working => OrbitStatusTone.working,
    AgenticTaskState.awaitingApproval => OrbitStatusTone.awaitingApproval,
    AgenticTaskState.idle => OrbitStatusTone.idle,
    AgenticTaskState.done => OrbitStatusTone.done,
    AgenticTaskState.error => OrbitStatusTone.error,
    AgenticTaskState.unknown => OrbitStatusTone.unknown,
  };
}

class AgenticModeHub extends StatefulWidget {
  final List<DetectedIdeStatus> detectedIdes;
  final List<AgenticWorkflow> workflows;
  final bool initialEnabled;
  final DateTime? nowOverride;
  final Duration maxSignalAge;
  final ValueChanged<bool>? onToggleEnabled;
  final ValueChanged<String>? onOpenApp;
  final VoidCallback? onOpenStatusFolder;

  const AgenticModeHub({
    super.key,
    required this.detectedIdes,
    this.workflows = const [],
    this.initialEnabled = false,
    this.nowOverride,
    this.maxSignalAge = const Duration(seconds: 60),
    this.onToggleEnabled,
    this.onOpenApp,
    this.onOpenStatusFolder,
  });

  @override
  State<AgenticModeHub> createState() => _AgenticModeHubState();
}

class _AgenticModeHubState extends State<AgenticModeHub> {
  late bool _enabled;
  bool _bannerDismissed = false;

  @override
  void initState() {
    super.initState();
    _enabled = widget.initialEnabled;
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.nowOverride ?? DateTime.now();
    final antigravity = widget.detectedIdes.where((i) => i.source == 'antigravity').firstOrNull;
    final claude = widget.detectedIdes.where((i) => i.source == 'claude_desktop').firstOrNull;
    final chatgpt = widget.detectedIdes.where((i) => i.source == 'chatgpt_desktop').firstOrNull;
    final runningIde = antigravity?.isRunning ?? false;

    final agState = antigravity == null
        ? AgenticTaskState.unknown
        : DetectedIdeStatus.resolveFreshState(
            antigravity.state,
            antigravity.updatedAt,
            maxAge: widget.maxSignalAge,
            now: now,
          );
    final claudeState = claude == null
        ? AgenticTaskState.unknown
        : DetectedIdeStatus.resolveFreshState(
            claude.state,
            claude.updatedAt,
            maxAge: widget.maxSignalAge,
            now: now,
          );
    final chatgptState = chatgpt == null
        ? AgenticTaskState.unknown
        : DetectedIdeStatus.resolveFreshState(
            chatgpt.state,
            chatgpt.updatedAt,
            maxAge: widget.maxSignalAge,
            now: now,
          );

    return Container(
      padding: const EdgeInsets.all(OrbitTokens.spaceMd),
      decoration: BoxDecoration(
        color: OrbitTokens.bgCard,
        borderRadius: BorderRadius.circular(OrbitTokens.radiusMd),
        border: Border.all(color: OrbitTokens.borderHairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.hub_outlined, size: 16, color: OrbitTokens.accentPrimary),
              const SizedBox(width: OrbitTokens.spaceSm),
              const Expanded(
                child: Text('Agentic Mode', style: OrbitTokens.typeH3),
              ),
              Switch(
                value: _enabled,
                onChanged: (v) {
                  setState(() => _enabled = v);
                  widget.onToggleEnabled?.call(v);
                },
              ),
            ],
          ),
          if (runningIde && !_bannerDismissed) ...[
            const SizedBox(height: OrbitTokens.spaceXs),
            Container(
              padding: const EdgeInsets.symmetric(
                horizontal: OrbitTokens.spaceSm,
                vertical: 6,
              ),
              decoration: BoxDecoration(
                color: OrbitTokens.accentSubtle,
                borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                border: Border.all(
                  color: OrbitTokens.accentPrimary.withValues(alpha: 0.4),
                ),
              ),
              child: Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Agentic IDE detected — read-only local signals only.',
                      style: TextStyle(fontSize: 11, color: OrbitTokens.accentBright),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Dismiss banner',
                    icon: const Icon(Icons.close, size: 14),
                    onPressed: () => setState(() => _bannerDismissed = true),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: OrbitTokens.spaceSm),
          Wrap(
            spacing: OrbitTokens.spaceSm,
            runSpacing: OrbitTokens.spaceXs,
            children: [
              _StatusChip(
                title: 'Antigravity IDE',
                state: agState,
                isRunning: antigravity?.isRunning ?? false,
                labelOverride: antigravity?.label,
              ),
              _StatusChip(
                title: 'Claude',
                state: claudeState,
                isRunning: claude?.isRunning ?? false,
                labelOverride: claude?.label,
              ),
              _StatusChip(
                title: 'ChatGPT',
                state: chatgptState,
                isRunning: chatgpt?.isRunning ?? false,
                labelOverride: chatgpt?.label,
              ),
            ],
          ),
          if ((antigravity?.isRunning == true && agState == AgenticTaskState.idle) ||
              (claude?.isRunning == true && claudeState == AgenticTaskState.idle) ||
              (chatgpt?.isRunning == true && chatgptState == AgenticTaskState.idle)) ...[
            const SizedBox(height: 6),
            const Text(
              'Running without hook — live Working/Done reads %LOCALAPPDATA%\\Orbit\\status\\<app>.json',
              style: TextStyle(fontSize: 10, color: OrbitTokens.textMuted),
            ),
          ],
          if (widget.onOpenApp != null || widget.onOpenStatusFolder != null) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                if (widget.onOpenApp != null) ...[
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      side: const BorderSide(color: OrbitTokens.borderHairline),
                    ),
                    onPressed: () => widget.onOpenApp!('antigravity'),
                    icon: const Icon(Icons.code, size: 13),
                    label: const Text('Open Antigravity', style: TextStyle(fontSize: 11)),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      side: const BorderSide(color: OrbitTokens.borderHairline),
                    ),
                    onPressed: () => widget.onOpenApp!('claude'),
                    icon: const Icon(Icons.chat_bubble_outline, size: 13),
                    label: const Text('Open Claude', style: TextStyle(fontSize: 11)),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      side: const BorderSide(color: OrbitTokens.borderHairline),
                    ),
                    onPressed: () => widget.onOpenApp!('chatgpt'),
                    icon: const Icon(Icons.auto_awesome, size: 13),
                    label: const Text('Open ChatGPT', style: TextStyle(fontSize: 11)),
                  ),
                ],
                if (widget.onOpenStatusFolder != null)
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      side: const BorderSide(color: OrbitTokens.borderHairline),
                    ),
                    onPressed: widget.onOpenStatusFolder,
                    icon: const Icon(Icons.folder_open_outlined, size: 13),
                    label: const Text('Status Hooks', style: TextStyle(fontSize: 11)),
                  ),
              ],
            ),
          ],
          if (widget.workflows.isNotEmpty) ...[
            const SizedBox(height: OrbitTokens.spaceMd),
            for (final wf in widget.workflows) ...[
              Text(wf.name, style: OrbitTokens.typeCompact),
              const SizedBox(height: 4),
              for (final step in wf.steps)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    children: [
                      _stepIcon(step.state),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          step.title,
                          style: const TextStyle(fontSize: 12),
                        ),
                      ),
                      Text(
                        step.state.name,
                        style: const TextStyle(
                          fontSize: 11,
                          color: OrbitTokens.textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Icon _stepIcon(WorkflowStepState state) {
    return switch (state) {
      WorkflowStepState.done =>
        const Icon(Icons.check_circle_outline, size: 14, color: OrbitTokens.statusDone),
      WorkflowStepState.working =>
        const Icon(Icons.sync, size: 14, color: OrbitTokens.statusWorking),
      WorkflowStepState.awaitingApproval =>
        const Icon(Icons.shield_outlined, size: 14, color: OrbitTokens.statusPaused),
      WorkflowStepState.failed =>
        const Icon(Icons.error_outline, size: 14, color: OrbitTokens.statusError),
      WorkflowStepState.skipped =>
        const Icon(Icons.skip_next_outlined, size: 14, color: OrbitTokens.statusIdle),
      WorkflowStepState.pending =>
        const Icon(Icons.radio_button_unchecked, size: 14, color: OrbitTokens.statusIdle),
    };
  }
}

class _StatusChip extends StatelessWidget {
  final String title;
  final AgenticTaskState state;
  final bool isRunning;
  final String? labelOverride;

  const _StatusChip({
    required this.title,
    required this.state,
    this.isRunning = false,
    this.labelOverride,
  });

  @override
  Widget build(BuildContext context) {
    final tone = toneForAgenticState(state);
    final showRunning =
        isRunning && state == AgenticTaskState.idle && labelOverride == 'Running';
    // Keep Running visually distinct from Working (never pretend an idle app is working).
    final displayTone = showRunning ? OrbitStatusTone.idle : tone;
    final displayLabel = showRunning ? 'Running' : tone.label;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: displayTone.color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
        border: Border.all(color: displayTone.color.withValues(alpha: 0.45)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            showRunning ? Icons.check_circle_outline : displayTone.icon,
            size: 12,
            color: displayTone.color,
          ),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              '$title · $displayLabel',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w600,
                color: displayTone.color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
