import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/orbit_tokens.dart';
import 'desktop_tools.dart';

/// Obsidian Glass approval modal (Stitch L4):
/// Displays exact tool, target, parameters, data impact, and source.
/// Opening this dialog NEVER executes the action; user must explicitly approve.
class ActionApprovalDialog extends StatelessWidget {
  final ProposedDesktopAction action;

  const ActionApprovalDialog({super.key, required this.action});

  static Future<bool> requestApproval(
    BuildContext context,
    ProposedDesktopAction action,
  ) async {
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => ActionApprovalDialog(action: action),
    );
    return result == true;
  }

  @override
  Widget build(BuildContext context) {
    final tone = OrbitStatusTone.awaitingApproval;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).pop(false),
      },
      child: AlertDialog(
        backgroundColor: OrbitTokens.bgCard,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(OrbitTokens.radiusLg),
          side: const BorderSide(color: OrbitTokens.borderStrong),
        ),
        title: Row(
          children: [
            Icon(tone.icon, color: tone.color, size: 20),
            const SizedBox(width: OrbitTokens.spaceSm),
            const Expanded(
              child: Text('Approve Desktop Action', style: OrbitTokens.typeH2),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: tone.color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
                border: Border.all(color: tone.color.withValues(alpha: 0.5)),
              ),
              child: Text(
                tone.label,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: tone.color,
                ),
              ),
            ),
          ],
        ),
        content: SizedBox(
          width: 440,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                action.summary,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: OrbitTokens.textPrimary,
                ),
              ),
              const SizedBox(height: OrbitTokens.spaceSm),
              const Wrap(
                spacing: OrbitTokens.spaceXs,
                runSpacing: OrbitTokens.spaceXs,
                children: [
                  _SafetyBadge(
                    icon: Icons.verified_outlined,
                    label: 'Schema Validated',
                  ),
                  _SafetyBadge(
                    icon: Icons.terminal_outlined,
                    label: 'No Arbitrary Shell',
                  ),
                ],
              ),
              const SizedBox(height: OrbitTokens.spaceMd),
              _DetailRow(label: 'Tool', value: action.tool.wireName, mono: true),
              const SizedBox(height: OrbitTokens.spaceSm),
              _DetailRow(label: 'Target', value: action.target),
              const SizedBox(height: OrbitTokens.spaceSm),
              _DetailRow(
                label: 'Data Impact',
                value: action.modifiesDataOrCaptures
                    ? 'Modifies data or captures screen/content'
                    : 'Read/control only (does not modify stored data)',
              ),
              const SizedBox(height: OrbitTokens.spaceSm),
              _DetailRow(label: 'Source', value: action.source),
              if (action.arguments.isNotEmpty) ...[
                const SizedBox(height: OrbitTokens.spaceMd),
                const Text(
                  'Parameters',
                  style: TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
                ),
                const SizedBox(height: OrbitTokens.spaceXs),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(OrbitTokens.spaceSm),
                  decoration: BoxDecoration(
                    color: OrbitTokens.bgElevated,
                    borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                    border: Border.all(color: OrbitTokens.borderHairline),
                  ),
                  child: Text(
                    action.arguments.entries
                        .map((e) => '${e.key}: ${e.value}')
                        .join('\n'),
                    style: OrbitTokens.tabularStyle(fontSize: 11),
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          OutlinedButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Reject'),
          ),
          FilledButton.icon(
            autofocus: true,
            onPressed: () => Navigator.of(context).pop(true),
            icon: const Icon(Icons.check, size: 16),
            label: const Text('Approve & Execute'),
          ),
        ],
      ),
    );
  }
}

class _SafetyBadge extends StatelessWidget {
  final IconData icon;
  final String label;

  const _SafetyBadge({required this.icon, required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: OrbitTokens.accentSubtle,
        borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
        border: Border.all(color: OrbitTokens.accentPrimary.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: OrbitTokens.accentBright),
          const SizedBox(width: 4),
          Text(
            label,
            style: const TextStyle(
              fontSize: 10,
              fontWeight: FontWeight.w600,
              color: OrbitTokens.accentBright,
            ),
          ),
        ],
      ),
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;
  final bool mono;

  const _DetailRow({
    required this.label,
    required this.value,
    this.mono = false,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 90,
          child: Text(
            '$label:',
            style: const TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: mono
                ? OrbitTokens.tabularStyle(fontSize: 12)
                : const TextStyle(fontSize: 12, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
