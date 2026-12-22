import 'package:flutter/material.dart';
import '../../core/theme/orbit_tokens.dart';
import 'desktop_tools.dart';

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
    return AlertDialog(
      backgroundColor: OrbitTokens.bgCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitTokens.radiusMd),
        side: const BorderSide(color: OrbitTokens.borderSubtle),
      ),
      title: const Row(
        children: [
          Icon(Icons.shield_outlined, color: OrbitTokens.accentWarning, size: 22),
          SizedBox(width: 8),
          Text('Approve Desktop Action?'),
        ],
      ),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _DetailRow(label: 'Operation', value: action.summary),
            const SizedBox(height: 8),
            _DetailRow(label: 'Tool', value: action.tool.wireName),
            const SizedBox(height: 8),
            _DetailRow(label: 'Target', value: action.target),
            const SizedBox(height: 8),
            _DetailRow(
              label: 'Impact',
              value: action.modifiesDataOrCaptures
                  ? 'Modifies data or captures screen/content'
                  : 'Read/launch only (does not modify stored data)',
            ),
            if (action.arguments.isNotEmpty) ...[
              const SizedBox(height: 12),
              const Text(
                'Parameters:',
                style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: OrbitTokens.bgElevated,
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                ),
                child: Text(
                  action.arguments.entries.map((e) => '${e.key}: ${e.value}').join('\n'),
                  style: const TextStyle(fontSize: 12, fontFamily: 'Consolas'),
                ),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Reject'),
        ),
        FilledButton.icon(
          onPressed: () => Navigator.of(context).pop(true),
          icon: const Icon(Icons.check, size: 16),
          label: const Text('Approve & Execute'),
        ),
      ],
    );
  }
}

class _DetailRow extends StatelessWidget {
  final String label;
  final String value;

  const _DetailRow({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 82,
          child: Text(
            '$label:',
            style: const TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
          ),
        ),
        Expanded(
          child: Text(
            value,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
          ),
        ),
      ],
    );
  }
}
