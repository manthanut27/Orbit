import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/orbit_tokens.dart';

// ---------------------------------------------------------------------------
// 1. Opt-in Local Git Repo Status (Read-Only, Zero .env/Secret/Source Reads)
// ---------------------------------------------------------------------------

enum LocalGitRepoState { clean, dirty, revoked, permissionDenied, unavailable }

/// Validates a user-selected local Git repository folder path.
/// Rejects empty paths, null bytes, and parent-directory traversal (`..`).
bool isValidOptInGitPath(String path) {
  final trimmed = path.trim();
  if (trimmed.isEmpty) return false;
  if (trimmed.contains('\u0000')) return false;
  final segments = trimmed.split(RegExp(r'[/\\]'));
  if (segments.any((s) => s == '..')) return false;
  return true;
}

class LocalGitRepoStatus {
  final String alias;
  final String path;
  final String? branch;
  final LocalGitRepoState state;
  final int ahead;
  final int behind;
  final int changedFileCount;
  final String? message;

  const LocalGitRepoStatus({
    required this.alias,
    required this.path,
    this.branch,
    required this.state,
    this.ahead = 0,
    this.behind = 0,
    this.changedFileCount = 0,
    this.message,
  });
}

class GitRepoEntry {
  final String alias;
  final String path;
  final LocalGitRepoStatus? status;

  const GitRepoEntry({
    required this.alias,
    required this.path,
    this.status,
  });
}

class GitRepoStatusWidget extends StatelessWidget {
  final List<GitRepoEntry> optedInRepos;
  final VoidCallback? onAddRepo;
  final ValueChanged<String>? onRemoveRepo;

  const GitRepoStatusWidget({
    super.key,
    required this.optedInRepos,
    this.onAddRepo,
    this.onRemoveRepo,
  });

  @override
  Widget build(BuildContext context) {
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
              const Icon(Icons.source_outlined, size: 16, color: OrbitTokens.accentPrimary),
              const SizedBox(width: OrbitTokens.spaceSm),
              const Expanded(
                child: Text('Local Git Status', style: OrbitTokens.typeH3),
              ),
              const _LocalOnlyBadge(),
              if (onAddRepo != null) ...[
                const SizedBox(width: OrbitTokens.spaceSm),
                IconButton(
                  tooltip: 'Opt in a local repo folder',
                  icon: const Icon(Icons.add, size: 16),
                  onPressed: onAddRepo,
                ),
              ],
            ],
          ),
          const SizedBox(height: OrbitTokens.spaceSm),
          if (optedInRepos.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: OrbitTokens.spaceSm),
              child: Text(
                'No folders opted in. Select local repositories to view read-only branch and dirty status. Orbit never reads .env files, credentials, or source contents.',
                style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
              ),
            )
          else
            for (final entry in optedInRepos)
              _GitRepoRow(
                entry: entry,
                onRemove: onRemoveRepo == null ? null : () => onRemoveRepo!(entry.path),
              ),
        ],
      ),
    );
  }
}

class _GitRepoRow extends StatelessWidget {
  final GitRepoEntry entry;
  final VoidCallback? onRemove;

  const _GitRepoRow({required this.entry, this.onRemove});

  @override
  Widget build(BuildContext context) {
    final validPath = isValidOptInGitPath(entry.path);
    final status = entry.status;
    final state = !validPath
        ? LocalGitRepoState.revoked
        : (status?.state ?? LocalGitRepoState.unavailable);

    final (IconData icon, Color color, String label) = switch (state) {
      LocalGitRepoState.clean => (Icons.check_circle_outline, OrbitTokens.statusDone, 'Clean'),
      LocalGitRepoState.dirty => (
          Icons.edit_note_outlined,
          OrbitTokens.statusPaused,
          '${status?.changedFileCount ?? 0} changed',
        ),
      LocalGitRepoState.revoked => (
          Icons.folder_off_outlined,
          OrbitTokens.statusError,
          'Access revoked / missing',
        ),
      LocalGitRepoState.permissionDenied => (
          Icons.lock_outline,
          OrbitTokens.statusError,
          'Permission denied',
        ),
      LocalGitRepoState.unavailable => (
          Icons.help_outline,
          OrbitTokens.statusUnknown,
          'Unavailable',
        ),
    };

    return Padding(
      padding: const EdgeInsets.only(top: OrbitTokens.spaceXs),
      child: Row(
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: OrbitTokens.spaceSm),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(entry.alias, style: OrbitTokens.typeCompact),
                Text(
                  status?.branch != null ? '${status!.branch} · $label' : label,
                  style: OrbitTokens.tabularStyle(fontSize: 11, color: color),
                ),
              ],
            ),
          ),
          if (state == LocalGitRepoState.clean || state == LocalGitRepoState.dirty)
            Text(
              '↑${status?.ahead ?? 0} ↓${status?.behind ?? 0}',
              style: OrbitTokens.tabularStyle(
                fontSize: 11,
                color: OrbitTokens.textSecondary,
              ),
            ),
          if (onRemove != null)
            IconButton(
              tooltip: 'Remove opted-in folder',
              icon: const Icon(Icons.close, size: 14),
              onPressed: onRemove,
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Loopback-Only Localhost Port / Dev-Server Monitor (Read-Only)
// ---------------------------------------------------------------------------

class LocalPortEntry {
  final String host;
  final int port;
  final String? processName;
  final String? label;

  const LocalPortEntry({
    required this.host,
    required this.port,
    this.processName,
    this.label,
  });

  String get localUrl => host == '::1' ? 'http://[::1]:$port' : 'http://$host:$port';
}

bool isLoopbackHost(String host) {
  final normalized = host.trim().toLowerCase();
  return normalized == '127.0.0.1' || normalized == '::1' || normalized == 'localhost';
}

/// Validates that [url] is a safe `http://` loopback URL with an explicit
/// valid TCP port (`1..65535`) and no embedded userinfo credentials.
bool isSafeLocalhostUrl(String url) {
  final trimmed = url.trim();
  if (trimmed.isEmpty) return false;
  final uri = Uri.tryParse(trimmed);
  if (uri == null) return false;
  if (uri.scheme.toLowerCase() != 'http') return false;
  if (!uri.hasAuthority || !uri.hasPort) return false;
  if (uri.userInfo.isNotEmpty) return false;
  if (uri.port < 1 || uri.port > 65535) return false;
  final host = uri.host.startsWith('[') && uri.host.endsWith(']')
      ? uri.host.substring(1, uri.host.length - 1)
      : uri.host;
  return isLoopbackHost(host);
}

/// Strictly filters socket entries to loopback bindings only (`127.0.0.1`,
/// `::1`, `localhost`) and valid TCP/UDP port numbers (`1..65535`).
List<LocalPortEntry> filterLoopbackPorts(List<LocalPortEntry> entries) {
  return entries
      .where((entry) => entry.port >= 1 && entry.port <= 65535 && isLoopbackHost(entry.host))
      .toList(growable: false);
}

class LocalhostPortMonitorWidget extends StatelessWidget {
  final List<LocalPortEntry> entries;
  final bool isAvailable;
  final ValueChanged<String>? onCopyUrl;
  final ValueChanged<String>? onOpenUrl;

  const LocalhostPortMonitorWidget({
    super.key,
    required this.entries,
    this.isAvailable = true,
    this.onCopyUrl,
    this.onOpenUrl,
  });

  @override
  Widget build(BuildContext context) {
    final loopback = filterLoopbackPorts(entries);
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
          const Row(
            children: [
              Icon(Icons.lan_outlined, size: 16, color: OrbitTokens.accentPrimary),
              SizedBox(width: OrbitTokens.spaceSm),
              Expanded(
                child: Text('Localhost Ports', style: OrbitTokens.typeH3),
              ),
              _LocalOnlyBadge(),
            ],
          ),
          const SizedBox(height: OrbitTokens.spaceSm),
          if (!isAvailable)
            const Text(
              'Port enumeration unavailable.',
              style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
            )
          else if (loopback.isEmpty)
            const Text(
              'No loopback dev servers detected (read-only: 127.0.0.1 / ::1 / localhost).',
              style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
            )
          else
            for (final entry in loopback)
              Padding(
                padding: const EdgeInsets.only(top: OrbitTokens.spaceXs),
                child: Row(
                  children: [
                    Text(
                      ':${entry.port}',
                      style: OrbitTokens.tabularStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: OrbitTokens.accentBright,
                      ),
                    ),
                    const SizedBox(width: OrbitTokens.spaceSm),
                    Expanded(
                      child: Text(
                        entry.label ?? entry.processName ?? entry.host,
                        overflow: TextOverflow.ellipsis,
                        style: OrbitTokens.typeCompact,
                      ),
                    ),
                    IconButton(
                      tooltip: 'Open in browser',
                      icon: const Icon(Icons.open_in_new, size: 14),
                      onPressed: isSafeLocalhostUrl(entry.localUrl)
                          ? () => onOpenUrl?.call(entry.localUrl)
                          : null,
                    ),
                    IconButton(
                      tooltip: 'Copy local URL',
                      icon: const Icon(Icons.copy_outlined, size: 14),
                      onPressed: () {
                        final url = entry.localUrl;
                        if (onCopyUrl != null) {
                          onCopyUrl!(url);
                        } else {
                          Clipboard.setData(ClipboardData(text: url));
                        }
                      },
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Network Throughput & VPN/Interface Indicator (Honest Unavailable)
// ---------------------------------------------------------------------------

enum VpnStatus { connected, disconnected, unknown }

class NetworkInterfaceSnapshot {
  final bool isAvailable;
  final String? interfaceName;
  final double? downloadKbps;
  final double? uploadKbps;
  final VpnStatus vpnStatus;

  const NetworkInterfaceSnapshot({
    required this.isAvailable,
    this.interfaceName,
    this.downloadKbps,
    this.uploadKbps,
    this.vpnStatus = VpnStatus.unknown,
  });

  const NetworkInterfaceSnapshot.unavailable()
      : isAvailable = false,
        interfaceName = null,
        downloadKbps = null,
        uploadKbps = null,
        vpnStatus = VpnStatus.unknown;
}

class NetworkVpnWidget extends StatelessWidget {
  final NetworkInterfaceSnapshot snapshot;

  const NetworkVpnWidget({super.key, required this.snapshot});

  String _formatRate(double? kbps) {
    if (kbps == null) return '—';
    if (kbps >= 1024) {
      return '${(kbps / 1024).toStringAsFixed(1)} MB/s';
    }
    return '${kbps.toStringAsFixed(0)} KB/s';
  }

  @override
  Widget build(BuildContext context) {
    final (IconData vpnIcon, Color vpnColor, String vpnLabel) = switch (snapshot.vpnStatus) {
      VpnStatus.connected => (Icons.vpn_lock, OrbitTokens.statusDone, 'VPN Connected'),
      VpnStatus.disconnected => (Icons.shield_outlined, OrbitTokens.textSecondary, 'No VPN'),
      VpnStatus.unknown => (Icons.help_outline, OrbitTokens.statusUnknown, 'VPN Unavailable'),
    };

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
          const Row(
            children: [
              Icon(Icons.network_check_outlined, size: 16, color: OrbitTokens.accentPrimary),
              SizedBox(width: OrbitTokens.spaceSm),
              Expanded(
                child: Text('Network & VPN', style: OrbitTokens.typeH3),
              ),
              _LocalOnlyBadge(),
            ],
          ),
          const SizedBox(height: OrbitTokens.spaceSm),
          if (!snapshot.isAvailable)
            const Text(
              'Network metrics unavailable.',
              style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
            )
          else ...[
            Text(
              snapshot.interfaceName ?? 'Interface unavailable',
              style: const TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
            ),
            const SizedBox(height: OrbitTokens.spaceXs),
            Wrap(
              spacing: OrbitTokens.spaceMd,
              runSpacing: OrbitTokens.spaceXs,
              children: [
                Text(
                  '↓ ${_formatRate(snapshot.downloadKbps)}',
                  style: OrbitTokens.tabularStyle(fontSize: 12, color: OrbitTokens.accentBright),
                ),
                Text(
                  '↑ ${_formatRate(snapshot.uploadKbps)}',
                  style: OrbitTokens.tabularStyle(fontSize: 12, color: OrbitTokens.textPrimary),
                ),
              ],
            ),
          ],
          const SizedBox(height: OrbitTokens.spaceXs),
          Row(
            children: [
              Icon(vpnIcon, size: 14, color: vpnColor),
              const SizedBox(width: OrbitTokens.spaceXs),
              Text(vpnLabel, style: TextStyle(fontSize: 11, color: vpnColor)),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Deterministic Local-Only Smart Clipboard Transforms (Zero Network/Logs)
// ---------------------------------------------------------------------------

enum ClipboardTransformType {
  trim,
  uppercase,
  lowercase,
  titleCase,
  prettyJson,
  minifyJson,
  urlEncode,
  urlDecode,
  base64Encode,
  base64Decode,
}

class ClipboardTransformResult {
  final bool success;
  final String? output;
  final String? errorMessage;

  const ClipboardTransformResult.ok(this.output)
      : success = true,
        errorMessage = null;

  const ClipboardTransformResult.err(this.errorMessage)
      : success = false,
        output = null;
}

/// Pure, deterministic, strictly local-only clipboard text transform.
/// Makes zero network calls, writes zero logs, and never touches Gemini/backend.
ClipboardTransformResult applyLocalClipboardTransform(
  String input,
  ClipboardTransformType transform,
) {
  try {
    switch (transform) {
      case ClipboardTransformType.trim:
        return ClipboardTransformResult.ok(input.trim());
      case ClipboardTransformType.uppercase:
        return ClipboardTransformResult.ok(input.toUpperCase());
      case ClipboardTransformType.lowercase:
        return ClipboardTransformResult.ok(input.toLowerCase());
      case ClipboardTransformType.titleCase:
        final transformed = input.replaceAllMapped(RegExp(r'\S+'), (match) {
          final word = match.group(0)!;
          if (word.length == 1) return word.toUpperCase();
          return '${word[0].toUpperCase()}${word.substring(1).toLowerCase()}';
        });
        return ClipboardTransformResult.ok(transformed);
      case ClipboardTransformType.prettyJson:
        final decoded = jsonDecode(input);
        return ClipboardTransformResult.ok(
          const JsonEncoder.withIndent('  ').convert(decoded),
        );
      case ClipboardTransformType.minifyJson:
        final decoded = jsonDecode(input);
        return ClipboardTransformResult.ok(jsonEncode(decoded));
      case ClipboardTransformType.urlEncode:
        return ClipboardTransformResult.ok(Uri.encodeComponent(input));
      case ClipboardTransformType.urlDecode:
        return ClipboardTransformResult.ok(Uri.decodeComponent(input));
      case ClipboardTransformType.base64Encode:
        return ClipboardTransformResult.ok(base64Encode(utf8.encode(input)));
      case ClipboardTransformType.base64Decode:
        final bytes = base64Decode(input.trim());
        return ClipboardTransformResult.ok(utf8.decode(bytes));
    }
  } on FormatException {
    return ClipboardTransformResult.err(
      'Invalid input for ${transform.name}. Content unchanged.',
    );
  } on ArgumentError {
    return ClipboardTransformResult.err(
      'Invalid input for ${transform.name}. Content unchanged.',
    );
  }
}

class SmartClipboardTransformsWidget extends StatefulWidget {
  final String initialText;
  final ValueChanged<String>? onApplyOutput;

  const SmartClipboardTransformsWidget({
    super.key,
    this.initialText = '',
    this.onApplyOutput,
  });

  @override
  State<SmartClipboardTransformsWidget> createState() =>
      _SmartClipboardTransformsWidgetState();
}

class _SmartClipboardTransformsWidgetState
    extends State<SmartClipboardTransformsWidget> {
  late final TextEditingController _controller;
  String? _errorText;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(text: widget.initialText);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _run(ClipboardTransformType transform) {
    final result = applyLocalClipboardTransform(_controller.text, transform);
    setState(() {
      if (result.success && result.output != null) {
        _errorText = null;
        _controller.text = result.output!;
        widget.onApplyOutput?.call(result.output!);
      } else {
        _errorText = result.errorMessage;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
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
          const Row(
            children: [
              Icon(Icons.content_paste_outlined, size: 16, color: OrbitTokens.accentPrimary),
              SizedBox(width: OrbitTokens.spaceSm),
              Expanded(
                child: Text('Smart Clipboard', style: OrbitTokens.typeH3),
              ),
              _LocalOnlyBadge(),
            ],
          ),
          const SizedBox(height: OrbitTokens.spaceSm),
          TextField(
            controller: _controller,
            maxLines: 3,
            style: OrbitTokens.typeMono,
            decoration: const InputDecoration(
              hintText: 'Paste text for deterministic local transform...',
            ),
          ),
          if (_errorText != null) ...[
            const SizedBox(height: OrbitTokens.spaceXs),
            Text(
              _errorText!,
              style: const TextStyle(fontSize: 11, color: OrbitTokens.statusError),
            ),
          ],
          const SizedBox(height: OrbitTokens.spaceSm),
          Wrap(
            spacing: OrbitTokens.spaceXs,
            runSpacing: OrbitTokens.spaceXs,
            children: [
              for (final t in ClipboardTransformType.values)
                ActionChip(
                  label: Text(t.name, style: const TextStyle(fontSize: 11)),
                  onPressed: () => _run(t),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _LocalOnlyBadge extends StatelessWidget {
  const _LocalOnlyBadge();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: OrbitTokens.accentSubtle,
        borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
        border: Border.all(color: OrbitTokens.accentPrimary.withValues(alpha: 0.4)),
      ),
      child: const Text(
        'Local-only',
        style: TextStyle(
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: OrbitTokens.accentBright,
        ),
      ),
    );
  }
}
