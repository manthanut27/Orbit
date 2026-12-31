import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/orbit_tokens.dart';
import 'orbit_voice_orb_3d.dart';

enum VoiceControlUiState {
  idle,
  listening,
  transcribing,
  review,
  permissionDenied,
  micUnavailable,
  error,
}

enum VoiceDestination {
  antigravityIde('Antigravity IDE'),
  claudeDesktop('Claude Desktop'),
  chatgptDesktop('ChatGPT Desktop'),
  orbitAction('Orbit Action');

  final String label;
  const VoiceDestination(this.label);
}

class VoiceControlSheet extends StatefulWidget {
  final VoiceControlUiState initialState;
  final String initialTranscript;
  final VoiceDestination initialDestination;
  final String? errorMessage;
  final void Function(String prompt, VoiceDestination destination)? onConfirmSend;
  final VoidCallback? onReRecord;
  final VoidCallback? onDiscard;

  const VoiceControlSheet({
    super.key,
    this.initialState = VoiceControlUiState.idle,
    this.initialTranscript = '',
    this.initialDestination = VoiceDestination.antigravityIde,
    this.errorMessage,
    this.onConfirmSend,
    this.onReRecord,
    this.onDiscard,
  });

  @override
  State<VoiceControlSheet> createState() => _VoiceControlSheetState();
}

class _VoiceControlSheetState extends State<VoiceControlSheet> {
  late VoiceDestination _destination;
  late TextEditingController _transcriptController;

  @override
  void initState() {
    super.initState();
    _destination = widget.initialDestination;
    _transcriptController = TextEditingController(text: widget.initialTranscript);
  }

  @override
  void dispose() {
    _transcriptController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.initialState;
    return Container(
      padding: const EdgeInsets.all(OrbitTokens.spaceLg),
      decoration: BoxDecoration(
        color: OrbitTokens.bgCard,
        borderRadius: BorderRadius.circular(OrbitTokens.radiusLg),
        border: Border.all(color: OrbitTokens.borderStrong),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.mic_none_outlined, size: 18, color: OrbitTokens.accentPrimary),
              const SizedBox(width: OrbitTokens.spaceSm),
              const Expanded(
                child: Text('Voice Control', style: OrbitTokens.typeH2),
              ),
              Text(
                state.name,
                style: OrbitTokens.tabularStyle(
                  fontSize: 11,
                  color: OrbitTokens.textSecondary,
                ),
              ),
            ],
          ),
          const SizedBox(height: OrbitTokens.spaceXs),
          const Text(
            'Audio discarded locally — never saved or logged',
            style: TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
          ),
          const SizedBox(height: OrbitTokens.spaceSm),
          Center(
            child: OrbitVoiceOrb3D(
              state: state,
              size: 100,
            ),
          ),
          const SizedBox(height: OrbitTokens.spaceSm),
          Wrap(
            spacing: OrbitTokens.spaceXs,
            runSpacing: OrbitTokens.spaceXs,
            children: [
              for (final dest in VoiceDestination.values)
                ChoiceChip(
                  label: Text(dest.label, style: const TextStyle(fontSize: 11)),
                  selected: _destination == dest,
                  onSelected: (_) => setState(() => _destination = dest),
                ),
            ],
          ),
          const SizedBox(height: OrbitTokens.spaceMd),
          if (state == VoiceControlUiState.permissionDenied)
            const _NoticeBanner(
              tone: OrbitStatusTone.error,
              text: 'Microphone permission denied. Enable access in Windows Privacy settings.',
            )
          else if (state == VoiceControlUiState.micUnavailable)
            _NoticeBanner(
              tone: OrbitStatusTone.unknown,
              text: widget.errorMessage ??
                  'Microphone or STT engine is unavailable on this device.',
            )
          else if (state == VoiceControlUiState.error)
            _NoticeBanner(
              tone: OrbitStatusTone.error,
              text: widget.errorMessage ?? 'Voice capture failed. Please retry.',
            )
          else if (state == VoiceControlUiState.listening)
            const _NoticeBanner(
              tone: OrbitStatusTone.working,
              text: 'Listening… nothing executes until you review and approve.',
            )
          else if (state == VoiceControlUiState.transcribing)
            const _NoticeBanner(
              tone: OrbitStatusTone.working,
              text: 'Transcribing locally…',
            )
          else ...[
            const _NoticeBanner(
              tone: OrbitStatusTone.awaitingApproval,
              text: 'Review before sending — nothing auto-dispatches',
            ),
            const SizedBox(height: OrbitTokens.spaceSm),
            TextField(
              controller: _transcriptController,
              maxLines: 3,
              style: OrbitTokens.typeBody,
              decoration: const InputDecoration(
                hintText: 'Editable prompt draft…',
              ),
            ),
          ],
          const SizedBox(height: OrbitTokens.spaceMd),
          Wrap(
            spacing: OrbitTokens.spaceSm,
            runSpacing: OrbitTokens.spaceSm,
            children: [
              OutlinedButton(
                onPressed: widget.onDiscard,
                child: const Text('Discard'),
              ),
              OutlinedButton.icon(
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: _transcriptController.text));
                },
                icon: const Icon(Icons.copy_outlined, size: 14),
                label: const Text('Copy Prompt'),
              ),
              OutlinedButton.icon(
                onPressed: widget.onReRecord,
                icon: const Icon(Icons.refresh, size: 14),
                label: const Text('Re-record'),
              ),
              FilledButton.icon(
                onPressed: state == VoiceControlUiState.review &&
                        _transcriptController.text.trim().isNotEmpty
                    ? () => widget.onConfirmSend?.call(
                          _transcriptController.text.trim(),
                          _destination,
                        )
                    : null,
                icon: const Icon(Icons.send_outlined, size: 14),
                label: const Text('Send & Approve'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _NoticeBanner extends StatelessWidget {
  final OrbitStatusTone tone;
  final String text;

  const _NoticeBanner({required this.tone, required this.text});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(OrbitTokens.spaceSm),
      decoration: BoxDecoration(
        color: tone.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
        border: Border.all(color: tone.color.withValues(alpha: 0.4)),
      ),
      child: Row(
        children: [
          Icon(tone.icon, size: 15, color: tone.color),
          const SizedBox(width: OrbitTokens.spaceSm),
          Expanded(
            child: Text(text, style: TextStyle(fontSize: 12, color: tone.color)),
          ),
        ],
      ),
    );
  }
}
