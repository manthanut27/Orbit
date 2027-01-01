import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import 'ledge_clipboard_store.dart';
import 'ledge_tray_store.dart';

// Orbit Island system palette (standalone so there is zero coupling to edits in flight).
const Color _kBlue = Color(0xFF0A84FF);
const Color _kOrange = Color(0xFFFF9F0A);
const Color _kGreen = Color(0xFF30D158);
const Color _kYellow = Color(0xFFFFD60A);
const Color _kRed = Color(0xFFFF453A);
const Color _kWhite55 = Color(0x8CFFFFFF);
const Color _kWhite18 = Color(0x2EFFFFFF);
const Color _kWhite10 = Color(0x1AFFFFFF);

/// Nullable snapshot of local hardware metrics for [LedgeStatsView].
///
/// Any `null` value renders honestly as `Unavailable` — readings are never
/// fabricated.
class LedgeStatsSnapshot {
  final double? memoryPercent;
  final String? memoryDetail;
  final double? cpuPercent;
  final String? cpuDetail;
  final double? gpuPercent;
  final String? gpuDetail;
  final double? powerPercent;
  final String? powerDetail;
  final bool? onCharging;

  const LedgeStatsSnapshot({
    this.memoryPercent,
    this.memoryDetail,
    this.cpuPercent,
    this.cpuDetail,
    this.gpuPercent,
    this.gpuDetail,
    this.powerPercent,
    this.powerDetail,
    this.onCharging,
  });

  static const LedgeStatsSnapshot unavailable = LedgeStatsSnapshot();
}

/// Orbit Island **Tray** tab body view.
///
/// Horizontal scrolling row of `52px` rounded file icons with filenames,
/// pin/remove actions, an add-file callback, and a clear-unpinned control.
class LedgeTrayView extends ConsumerWidget {
  final VoidCallback? onAddFile;
  final ValueChanged<LedgeTrayItem>? onOpenItem;

  const LedgeTrayView({
    super.key,
    this.onAddFile,
    this.onOpenItem,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(ledgeTrayProvider);
    final notifier = ref.read(ledgeTrayProvider.notifier);
    final hasUnpinned = items.any((item) => !item.pinned);

    return SizedBox(
      height: 168,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Row(
          children: [
            Expanded(
              child: items.isEmpty
                  ? _TrayEmptyState(onAddFile: onAddFile)
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 2,
                        vertical: 2,
                      ),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 10),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return _TrayFileTile(
                          item: item,
                          onOpen: onOpenItem != null
                              ? () => onOpenItem!(item)
                              : null,
                          onTogglePin: () => notifier.togglePin(item.path),
                          onRemove: () => notifier.remove(item.path),
                        );
                      },
                    ),
            ),
            const SizedBox(width: 12),
            Container(width: 1, height: 104, color: _kWhite10),
            const SizedBox(width: 12),
            SizedBox(
              width: 48,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _TraySideAction(
                    icon: Icons.add,
                    label: 'Add',
                    tooltip: 'Add file link',
                    onTap: onAddFile,
                    accent: _kBlue,
                  ),
                  const SizedBox(height: 12),
                  _TraySideAction(
                    icon: Icons.delete_sweep_outlined,
                    label: 'Clear',
                    tooltip: 'Clear unpinned',
                    onTap: hasUnpinned ? notifier.clearUnpinned : null,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TrayEmptyState extends StatelessWidget {
  final VoidCallback? onAddFile;

  const _TrayEmptyState({this.onAddFile});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.08),
                shape: BoxShape.circle,
                border: Border.all(color: _kWhite10),
              ),
              child: const Icon(
                Icons.inbox_outlined,
                size: 19,
                color: _kWhite55,
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'Tray is empty',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 2),
            const Text(
              'In-memory file links only — never copied.',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 11, color: _kWhite55),
            ),
            if (onAddFile != null) ...[
              const SizedBox(height: 10),
              FilledButton.icon(
                onPressed: onAddFile,
                icon: const Icon(Icons.add, size: 15),
                label: const Text('Add file'),
                style: FilledButton.styleFrom(
                  backgroundColor: _kBlue,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  minimumSize: const Size(0, 32),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _TraySideAction extends StatelessWidget {
  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback? onTap;
  final Color? accent;

  const _TraySideAction({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
    this.accent,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = enabled ? Colors.white : _kWhite55;
    final bg = enabled
        ? (accent != null ? accent!.withValues(alpha: 0.24) : _kWhite18)
        : _kWhite10;
    final border = enabled
        ? (accent != null ? accent!.withValues(alpha: 0.6) : _kWhite18)
        : _kWhite10;
    final labelColor =
        enabled ? Colors.white.withValues(alpha: 0.9) : _kWhite55;

    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: bg,
                  shape: BoxShape.circle,
                  border: Border.all(color: border),
                ),
                child: Icon(icon, size: 17, color: fg),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w500,
                  color: labelColor,
                  height: 1.1,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TrayFileTile extends StatelessWidget {
  final LedgeTrayItem item;
  final VoidCallback? onOpen;
  final VoidCallback onTogglePin;
  final VoidCallback onRemove;

  const _TrayFileTile({
    required this.item,
    required this.onTogglePin,
    required this.onRemove,
    this.onOpen,
  });

  (IconData, Color) _iconForExtension(String ext) {
    return switch (ext) {
      'png' || 'jpg' || 'jpeg' || 'webp' || 'gif' || 'svg' => (
          Icons.image_outlined,
          _kBlue,
        ),
      'mp4' || 'mov' || 'webm' || 'mkv' => (
          Icons.movie_outlined,
          _kOrange,
        ),
      'mp3' || 'wav' || 'flac' || 'm4a' || 'ogg' => (
          Icons.audiotrack_outlined,
          _kGreen,
        ),
      'pdf' || 'doc' || 'docx' || 'txt' || 'md' => (
          Icons.description_outlined,
          _kYellow,
        ),
      'dart' || 'ts' || 'js' || 'py' || 'json' || 'yaml' || 'sql' => (
          Icons.code_rounded,
          _kBlue,
        ),
      'zip' || 'tar' || 'gz' || '7z' => (
          Icons.folder_zip_outlined,
          _kOrange,
        ),
      _ => (Icons.insert_drive_file_outlined, _kWhite55),
    };
  }

  @override
  Widget build(BuildContext context) {
    final (icon, tint) = _iconForExtension(item.extension);

    return SizedBox(
      width: 88,
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          SizedBox(
            width: 76,
            height: 62,
            child: Stack(
              children: [
                Positioned(
                  top: 6,
                  left: 12,
                  child: InkWell(
                    onTap: onOpen,
                    borderRadius: BorderRadius.circular(14),
                    child: Container(
                      width: 52,
                      height: 52,
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.08),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: item.pinned
                              ? _kBlue.withValues(alpha: 0.65)
                              : _kWhite10,
                        ),
                      ),
                      child: Icon(icon, size: 24, color: tint),
                    ),
                  ),
                ),
                Positioned(
                  top: 0,
                  left: 2,
                  child: _MiniIconBadge(
                    icon: item.pinned
                        ? Icons.push_pin
                        : Icons.push_pin_outlined,
                    color: item.pinned ? _kBlue : _kWhite55,
                    tooltip: item.pinned ? 'Unpin' : 'Pin',
                    onTap: onTogglePin,
                  ),
                ),
                Positioned(
                  top: 0,
                  right: 2,
                  child: _MiniIconBadge(
                    icon: Icons.close,
                    color: _kWhite55,
                    tooltip: 'Remove link',
                    onTap: onRemove,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 6),
          Tooltip(
            message: item.name,
            child: Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 11,
                height: 1.2,
                fontWeight: FontWeight.w500,
                color: Colors.white,
              ),
            ),
          ),
          if (item.extension.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              item.extension.toUpperCase(),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 9.5,
                fontWeight: FontWeight.w500,
                color: _kWhite55,
                height: 1.1,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Orbit Island **Clipboard** tab body view.
///
/// Horizontal scrolling row of `150px` cards showing a 4-line text preview,
/// relative age, pin toggle, click-to-copy, and clear button. Strictly
/// in-memory only.
class LedgeClipboardView extends ConsumerWidget {
  final ValueChanged<LedgeClipItem>? onCopy;

  const LedgeClipboardView({
    super.key,
    this.onCopy,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(ledgeClipboardProvider);
    final notifier = ref.read(ledgeClipboardProvider.notifier);
    final hasUnpinned = items.any((item) => !item.pinned);

    return SizedBox(
      height: 120,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        child: Row(
          children: [
            Expanded(
              child: items.isEmpty
                  ? const _EmptyNookState(
                      icon: Icons.content_paste_off_outlined,
                      title: 'Clipboard is empty',
                      subtitle: 'In-memory only — never logged or synced.',
                    )
                  : ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(width: 8),
                      itemBuilder: (context, index) {
                        final item = items[index];
                        return _ClipCard(
                          item: item,
                          onCopy: () {
                            if (onCopy != null) {
                              onCopy!(item);
                            } else {
                              Clipboard.setData(ClipboardData(text: item.text));
                            }
                          },
                          onTogglePin: () => notifier.togglePin(item.id),
                          onRemove: () => notifier.remove(item.id),
                        );
                      },
                    ),
            ),
            const SizedBox(width: 10),
            Container(width: 1, height: 72, color: _kWhite10),
            const SizedBox(width: 10),
            _NookSideButton(
              icon: Icons.delete_sweep_outlined,
              tooltip: 'Clear unpinned clips',
              onTap: hasUnpinned ? notifier.clearUnpinned : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _ClipCard extends StatelessWidget {
  final LedgeClipItem item;
  final VoidCallback onCopy;
  final VoidCallback onTogglePin;
  final VoidCallback onRemove;

  const _ClipCard({
    required this.item,
    required this.onCopy,
    required this.onTogglePin,
    required this.onRemove,
  });

  String _relativeAge(DateTime copiedAt) {
    final diff = DateTime.now().difference(copiedAt);
    if (diff.inSeconds < 60) return 'now';
    if (diff.inMinutes < 60) return '${diff.inMinutes}m';
    if (diff.inHours < 24) return '${diff.inHours}h';
    return '${diff.inDays}d';
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 150,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onCopy,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: item.pinned
                    ? _kBlue.withValues(alpha: 0.65)
                    : _kWhite10,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Text(
                    item.text,
                    maxLines: 4,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      height: 1.3,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Text(
                      _relativeAge(item.copiedAt),
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w500,
                        color: _kWhite55,
                        fontFeatures: [FontFeature.tabularFigures()],
                      ),
                    ),
                    const Spacer(),
                    InkWell(
                      onTap: onTogglePin,
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.all(2),
                        child: Icon(
                          item.pinned
                              ? Icons.push_pin
                              : Icons.push_pin_outlined,
                          size: 13,
                          color: item.pinned ? _kBlue : _kWhite55,
                        ),
                      ),
                    ),
                    const SizedBox(width: 2),
                    InkWell(
                      onTap: onRemove,
                      borderRadius: BorderRadius.circular(6),
                      child: const Padding(
                        padding: EdgeInsets.all(2),
                        child: Icon(
                          Icons.close,
                          size: 13,
                          color: _kWhite55,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Orbit Island **Stats** tab body view.
///
/// Four tiles (`Memory`, `CPU`, `GPU`, `Power`) with `22px` tabular numerals
/// and `4px` color-coded bars (`<70%` green, `<90%` yellow, `>=90%` red).
/// Displays `Unavailable` honestly when a reading is missing.
class LedgeStatsView extends StatelessWidget {
  final LedgeStatsSnapshot snapshot;

  const LedgeStatsView({
    super.key,
    this.snapshot = LedgeStatsSnapshot.unavailable,
  });

  @override
  Widget build(BuildContext context) {
    final powerLabel = snapshot.onCharging == true ? 'Charging' : 'Battery';

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 86,
                  child: _StatTile(
                    label: 'Memory',
                    percent: snapshot.memoryPercent,
                    detail: snapshot.memoryDetail,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 86,
                  child: _StatTile(
                    label: 'CPU',
                    percent: snapshot.cpuPercent,
                    detail: snapshot.cpuDetail,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Expanded(
                child: SizedBox(
                  height: 86,
                  child: _StatTile(
                    label: 'GPU',
                    percent: snapshot.gpuPercent,
                    detail: snapshot.gpuDetail,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: SizedBox(
                  height: 86,
                  child: _StatTile(
                    label: 'Power',
                    percent: snapshot.powerPercent,
                    detail: snapshot.powerDetail ??
                        (snapshot.onCharging != null ? powerLabel : null),
                    isBatteryMetric: true,
                    onCharging: snapshot.onCharging == true,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  final String label;
  final double? percent;
  final String? detail;
  final bool isBatteryMetric;
  final bool onCharging;

  const _StatTile({
    required this.label,
    required this.percent,
    this.detail,
    this.isBatteryMetric = false,
    this.onCharging = false,
  });

  Color _barColor(double value) {
    if (isBatteryMetric) {
      if (onCharging) return _kGreen;
      if (value < 20) return _kRed;
      if (value < 40) return _kYellow;
      return _kGreen;
    }
    if (value < 70) return _kGreen;
    if (value < 90) return _kYellow;
    return _kRed;
  }

  @override
  Widget build(BuildContext context) {
    final available = percent != null && percent!.isFinite;
    final clamped = available ? percent!.clamp(0.0, 100.0) : 0.0;
    final valueText = available ? '${clamped.round()}%' : 'Unavailable';
    final barColor = available ? _barColor(clamped) : _kWhite18;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 9),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _kWhite10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: _kWhite55,
            ),
          ),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valueText,
              maxLines: 1,
              style: TextStyle(
                fontSize: available ? 22 : 14,
                fontWeight: FontWeight.w600,
                color: available ? Colors.white : _kWhite55,
                fontFeatures: const [FontFeature.tabularFigures()],
                height: 1.1,
              ),
            ),
          ),
          Text(
            detail ?? (available ? 'Live' : 'No sensor data'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 10,
              color: _kWhite55,
            ),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: SizedBox(
              height: 4,
              width: double.infinity,
              child: Stack(
                children: [
                  Container(color: _kWhite10),
                  if (available)
                    FractionallySizedBox(
                      widthFactor: clamped / 100.0,
                      child: Container(color: barColor),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _EmptyNookState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const _EmptyNookState({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 22, color: _kWhite55),
          const SizedBox(width: 10),
          Flexible(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: Colors.white,
                  ),
                ),
                Text(
                  subtitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, color: _kWhite55),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _NookSideButton extends StatelessWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;

  const _NookSideButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final enabled = onTap != null;
    final fg = enabled ? Colors.white : _kWhite55;
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          width: 34,
          height: 34,
          decoration: BoxDecoration(
            color: enabled ? _kWhite18 : _kWhite10,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, size: 17, color: fg),
        ),
      ),
    );
  }
}

class _MiniIconBadge extends StatelessWidget {
  final IconData icon;
  final Color color;
  final String tooltip;
  final VoidCallback onTap;

  const _MiniIconBadge({
    required this.icon,
    required this.color,
    required this.tooltip,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Container(
          width: 18,
          height: 18,
          decoration: BoxDecoration(
            color: const Color(0xE6000000),
            shape: BoxShape.circle,
            border: Border.all(color: _kWhite18, width: 0.75),
          ),
          child: Icon(icon, size: 10, color: color),
        ),
      ),
    );
  }
}
