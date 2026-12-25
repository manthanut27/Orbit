import 'dart:io';
import 'package:path/path.dart' as p;
import '../../core/networking/api_client.dart';
import '../../platform/windows/windows_native_bridge.dart';

enum DesktopToolName {
  openApplication('open_application'),
  searchFiles('search_files'),
  readSelectedFile('read_selected_file'),
  createTask('create_task'),
  updateTask('update_task'),
  searchWeb('search_web'),
  summarizeSelectedContent('summarize_selected_content'),
  mediaControl('media_control'),
  captureScreenshot('capture_screenshot'),
  applyWindowSnapPreset('apply_window_snap_preset'),
  launchAppProfile('launch_app_profile'),
  switchVirtualDesktop('switch_virtual_desktop'),
  setFocusAssist('set_focus_assist'),
  setDisplaySetting('set_display_setting'),
  controlAmbientMixer('control_ambient_mixer'),
  draftWhatsappMessage('draft_whatsapp_message');

  final String wireName;
  const DesktopToolName(this.wireName);

  static DesktopToolName? fromWire(String name) {
    for (final v in values) {
      if (v.wireName == name) return v;
    }
    return null;
  }
}

class ProposedDesktopAction {
  final DesktopToolName tool;
  final String summary;
  final String target;
  final Map<String, dynamic> arguments;
  final bool modifiesDataOrCaptures;
  final bool requiresExplicitApproval;
  final String source;

  const ProposedDesktopAction({
    required this.tool,
    required this.summary,
    required this.target,
    required this.arguments,
    required this.modifiesDataOrCaptures,
    this.requiresExplicitApproval = true,
    this.source = 'ai',
  });
}

class DesktopActionResult {
  final bool executed;
  final bool approved;
  final String message;
  final dynamic data;

  const DesktopActionResult({
    required this.executed,
    required this.approved,
    required this.message,
    this.data,
  });
}

class DesktopToolValidator {
  static const _blockedExecutables = [
    'cmd.exe',
    'powershell.exe',
    'pwsh.exe',
    'wscript.exe',
    'cscript.exe',
    'mshta.exe',
    'rundll32.exe',
    'bash.exe',
    'sh.exe',
  ];

  static bool _isBlockedTarget(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.isEmpty ||
        lower.contains('..') ||
        lower.contains('\u0000') ||
        lower.contains('\r') ||
        lower.contains('\n')) {
      return true;
    }
    for (final blocked in _blockedExecutables) {
      if (lower == blocked || lower.endsWith('\\$blocked') || lower.endsWith('/$blocked')) {
        return true;
      }
    }
    // Reject obvious shell metacharacters / command chaining in executable targets.
    if (RegExp(r'[;&|`$<>]').hasMatch(raw)) return true;
    return false;
  }

  static final RegExp _controlChars = RegExp(r'[\x00-\x1F\x7F]');
  static final RegExp _digits7To15 = RegExp(r'^\d{7,15}$');

  /// Sanitizes a phone number by stripping spaces, dashes, parentheses, and '+'.
  /// Throws [ArgumentError] if the result is not 7..15 ASCII digits.
  static String sanitizeWhatsappPhone(String raw) {
    final cleaned = raw.replaceAll(RegExp(r'[\s\-+()]'), '');
    if (!_digits7To15.hasMatch(cleaned)) {
      throw ArgumentError('Phone number must contain 7 to 15 digits.');
    }
    return cleaned;
  }

  /// Builds an official documented `whatsapp://send?...` URI with
  /// URL-encoded query parameters. Never auto-sends.
  static String buildWhatsappSendUri({
    required String message,
    String? phone,
  }) {
    final encodedText = Uri.encodeQueryComponent(message);
    if (phone != null && phone.isNotEmpty) {
      final encodedPhone = Uri.encodeQueryComponent(phone);
      return 'whatsapp://send?phone=$encodedPhone&text=$encodedText';
    }
    return 'whatsapp://send?text=$encodedText';
  }

  static bool _isAllowedAppTarget(String raw) {
    if (_isBlockedTarget(raw)) return false;
    final lower = raw.trim().toLowerCase();
    // Disallow dangerous URI schemes passed as app targets.
    if (RegExp(r'^(javascript|vbscript|file|cmd|powershell|ms-msdt|search-ms):').hasMatch(lower)) {
      return false;
    }
    return true;
  }

  static ProposedDesktopAction validateProposal(
    String rawToolName,
    Map<String, dynamic> args, {
    String source = 'ai',
  }) {
    final tool = DesktopToolName.fromWire(rawToolName);
    if (tool == null) {
      throw ArgumentError('Tool "$rawToolName" is not in the allowlist.');
    }

    switch (tool) {
      case DesktopToolName.openApplication:
        final type = (args['type'] as String?)?.trim() ?? 'app';
        if (!const ['app', 'file', 'folder', 'url'].contains(type)) {
          throw ArgumentError('Unsupported open_application target type "$type".');
        }
        final target = (args['target'] as String?)?.trim() ?? '';
        if (type == 'url') {
          final uri = Uri.tryParse(target);
          if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
            throw ArgumentError('Only http/https URLs are permitted.');
          }
        } else if (!_isAllowedAppTarget(target)) {
          throw ArgumentError('Invalid or disallowed application target.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Open application or shortcut',
          target: target,
          arguments: {'target': target, 'type': type},
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.searchFiles:
        final folder = (args['folderPath'] as String?)?.trim() ?? '';
        final query = (args['query'] as String?)?.trim() ?? '';
        if (folder.isEmpty || folder.contains('..') || folder.contains('\u0000')) {
          throw ArgumentError('A valid approved folder path is required.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Search files in folder',
          target: folder,
          arguments: {'folderPath': folder, 'query': query},
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.readSelectedFile:
        final filePath = (args['filePath'] as String?)?.trim() ?? '';
        if (filePath.isEmpty || filePath.contains('..') || filePath.contains('\u0000')) {
          throw ArgumentError('Invalid file path.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Read selected local file',
          target: filePath,
          arguments: {'filePath': filePath},
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.createTask:
        final title = (args['title'] as String?)?.trim() ?? '';
        if (title.isEmpty) throw ArgumentError('Task title is required.');
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Create a new task',
          target: title,
          arguments: {
            'title': title,
            'priority': args['priority'] ?? 'medium',
            if (args['due_at'] != null) 'due_at': args['due_at'],
          },
          modifiesDataOrCaptures: true,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.updateTask:
        final taskId = (args['id'] as String?)?.trim() ?? '';
        if (taskId.isEmpty) throw ArgumentError('Task ID is required.');
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Update existing task',
          target: taskId,
          arguments: args,
          modifiesDataOrCaptures: true,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.searchWeb:
        final query = (args['query'] as String?)?.trim() ?? '';
        if (query.isEmpty) throw ArgumentError('Search query is required.');
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Search web via Orbit backend',
          target: query,
          arguments: {'query': query, 'maxResults': args['maxResults'] ?? 5},
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.summarizeSelectedContent:
        final content = (args['content'] as String?)?.trim() ?? '';
        if (content.isEmpty) throw ArgumentError('Content to summarize is required.');
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Summarize user-provided content',
          target: '${content.length} characters',
          arguments: {'content': content},
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.mediaControl:
        final action = (args['action'] as String?)?.trim() ?? 'playPause';
        if (!const ['playPause', 'next', 'previous', 'mute'].contains(action)) {
          throw ArgumentError('Unsupported media action.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Control Windows media playback',
          target: action,
          arguments: {'action': action},
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.captureScreenshot:
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Capture primary display screenshot to local Captures folder',
          target: 'Primary Display',
          arguments: const {},
          modifiesDataOrCaptures: true,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.applyWindowSnapPreset:
        final presetId = (args['presetId'] as String?)?.trim() ?? '';
        final presetName = (args['name'] as String?)?.trim() ?? presetId;
        final x = args['xFraction'];
        final y = args['yFraction'];
        final w = args['widthFraction'];
        final h = args['heightFraction'];
        if (presetId.isEmpty || x is! num || y is! num || w is! num || h is! num) {
          throw ArgumentError('Valid presetId and numeric zone fractions are required.');
        }
        final zone = WindowSnapZone(
          xFraction: x.toDouble(),
          yFraction: y.toDouble(),
          widthFraction: w.toDouble(),
          heightFraction: h.toDouble(),
        );
        if (!zone.isValid) {
          throw ArgumentError('Window snap zone fractions must fit within [0, 1].');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Apply window snap preset',
          target: presetName,
          arguments: {
            'presetId': presetId,
            'name': presetName,
            'xFraction': zone.xFraction,
            'yFraction': zone.yFraction,
            'widthFraction': zone.widthFraction,
            'heightFraction': zone.heightFraction,
          },
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.launchAppProfile:
        final profileName = (args['profileName'] as String?)?.trim() ?? '';
        final rawTargets = args['targets'];
        if (profileName.isEmpty || rawTargets is! List || rawTargets.isEmpty) {
          throw ArgumentError('profileName and a non-empty targets list are required.');
        }
        final validatedTargets = <Map<String, String>>[];
        for (final raw in rawTargets) {
          if (raw is! Map) {
            throw ArgumentError('Each profile target must be an object.');
          }
          final type = (raw['type'] as String?)?.trim() ?? 'app';
          final target = (raw['target'] as String?)?.trim() ?? '';
          if (!const ['app', 'file', 'folder', 'url'].contains(type)) {
            throw ArgumentError('Unsupported profile target type "$type".');
          }
          if (type == 'url') {
            final uri = Uri.tryParse(target);
            if (uri == null || (uri.scheme != 'http' && uri.scheme != 'https')) {
              throw ArgumentError('Only http/https URLs are permitted in app profiles.');
            }
          } else if (_isBlockedTarget(target)) {
            throw ArgumentError('Disallowed executable or unsafe path in app profile.');
          }
          validatedTargets.add({'type': type, 'target': target});
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Launch app profile',
          target: profileName,
          arguments: {'profileName': profileName, 'targets': validatedTargets},
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.switchVirtualDesktop:
        final index = args['index'];
        if (index is! int || index < 0) {
          throw ArgumentError('Virtual desktop index must be a non-negative integer.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Switch Windows virtual desktop',
          target: 'Desktop ${index + 1}',
          arguments: {'index': index},
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.setFocusAssist:
        final mode = (args['mode'] as String?)?.trim() ?? '';
        if (!const ['off', 'priorityOnly', 'alarmsOnly'].contains(mode)) {
          throw ArgumentError('Focus Assist mode must be off, priorityOnly, or alarmsOnly.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Set Windows Focus Assist / DND',
          target: mode,
          arguments: {'mode': mode},
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.setDisplaySetting:
        final hasBrightness = args.containsKey('brightnessPercent');
        final hasNightLight = args.containsKey('nightLightEnabled');
        if (!hasBrightness && !hasNightLight) {
          throw ArgumentError('Specify brightnessPercent or nightLightEnabled.');
        }
        if (hasBrightness) {
          final b = args['brightnessPercent'];
          if (b is! int || b < 0 || b > 100) {
            throw ArgumentError('brightnessPercent must be an integer between 0 and 100.');
          }
        }
        if (hasNightLight && args['nightLightEnabled'] is! bool) {
          throw ArgumentError('nightLightEnabled must be a boolean.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Adjust display setting',
          target: hasBrightness
              ? 'Brightness ${args['brightnessPercent']}%'
              : 'Night Light ${args['nightLightEnabled'] == true ? 'On' : 'Off'}',
          arguments: {
            if (hasBrightness) 'brightnessPercent': args['brightnessPercent'],
            if (hasNightLight) 'nightLightEnabled': args['nightLightEnabled'],
          },
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.controlAmbientMixer:
        final action = (args['action'] as String?)?.trim() ?? '';
        if (!const ['play', 'pause', 'mute', 'unmute', 'setVolume'].contains(action)) {
          throw ArgumentError('Unsupported ambient mixer action.');
        }
        if (action == 'setVolume') {
          final vol = args['volume'];
          if (vol is! num || vol < 0.0 || vol > 1.0) {
            throw ArgumentError('volume must be a number between 0.0 and 1.0.');
          }
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Control local ambient audio mixer',
          target: action,
          arguments: {
            'action': action,
            if (args.containsKey('volume')) 'volume': (args['volume'] as num).toDouble(),
          },
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );

      case DesktopToolName.draftWhatsappMessage:
        final rawMessage = args['message'];
        if (rawMessage is! String) {
          throw ArgumentError('WhatsApp message text is required.');
        }
        if (_controlChars.hasMatch(rawMessage)) {
          throw ArgumentError('WhatsApp message cannot contain control characters.');
        }
        final message = rawMessage.trim();
        if (message.isEmpty || message.length > 1000) {
          throw ArgumentError('WhatsApp message must be between 1 and 1000 characters.');
        }
        String? sanitizedPhone;
        if (args.containsKey('phone') && args['phone'] != null) {
          final rawPhone = args['phone'];
          if (rawPhone is! String) {
            throw ArgumentError('Phone number must be a string.');
          }
          if (rawPhone.trim().isNotEmpty) {
            sanitizedPhone = sanitizeWhatsappPhone(rawPhone);
          }
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Open WhatsApp with pre-filled message (press Send manually)',
          target: sanitizedPhone != null
              ? 'WhatsApp ($sanitizedPhone)'
              : 'WhatsApp draft',
          arguments: {
            'message': message,
            'phone': ?sanitizedPhone,
          },
          modifiesDataOrCaptures: false,
          requiresExplicitApproval: true,
          source: source,
        );
    }
  }
}

class DesktopActionExecutor {
  final WindowsNativeBridge _native;
  final OrbitApiClient _api;
  final Future<void> Function(String title, String priority) _onCreateTask;
  final Future<void> Function(Map<String, dynamic> args) _onUpdateTask;
  final Future<void> Function(Map<String, dynamic> args)? _onAmbientMixerAction;

  DesktopActionExecutor({
    required this._native,
    required this._api,
    required this._onCreateTask,
    required this._onUpdateTask,
    this._onAmbientMixerAction,
  });

  /// Executes an action ONLY after explicit user approval (userApproved == true).
  Future<DesktopActionResult> executeApproved(
    ProposedDesktopAction action, {
    required bool userApproved,
  }) async {
    if (!userApproved) {
      return const DesktopActionResult(
        executed: false,
        approved: false,
        message: 'Action rejected by user.',
      );
    }

    // Revalidate at execution time to prevent TOCTOU issues.
    final revalidated = DesktopToolValidator.validateProposal(
      action.tool.wireName,
      action.arguments,
      source: action.source,
    );

    switch (revalidated.tool) {
      case DesktopToolName.openApplication:
        final ok = await _native.launchTarget(
          type: (revalidated.arguments['type'] as String?) ?? 'app',
          target: revalidated.arguments['target'] as String,
        );
        return DesktopActionResult(
          executed: ok,
          approved: true,
          message: ok ? 'Opened ${revalidated.target}' : 'Failed to open ${revalidated.target}',
        );

      case DesktopToolName.searchFiles:
        final files = await _native.searchFilesInApprovedFolder(
          folderPath: revalidated.arguments['folderPath'] as String,
          query: revalidated.arguments['query'] as String,
        );
        return DesktopActionResult(
          executed: true,
          approved: true,
          message: 'Found ${files.length} file(s).',
          data: files,
        );

      case DesktopToolName.readSelectedFile:
        final normalized = p.normalize(revalidated.arguments['filePath'] as String);
        final f = File(normalized);
        if (!f.existsSync()) {
          return const DesktopActionResult(
            executed: false,
            approved: true,
            message: 'Selected file does not exist.',
          );
        }
        final content = await f.readAsString();
        return DesktopActionResult(
          executed: true,
          approved: true,
          message: 'Read ${content.length} characters.',
          data: content,
        );

      case DesktopToolName.createTask:
        await _onCreateTask(
          revalidated.arguments['title'] as String,
          (revalidated.arguments['priority'] as String?) ?? 'medium',
        );
        return DesktopActionResult(
          executed: true,
          approved: true,
          message: 'Created task "${revalidated.target}".',
        );

      case DesktopToolName.updateTask:
        await _onUpdateTask(revalidated.arguments);
        return DesktopActionResult(
          executed: true,
          approved: true,
          message: 'Updated task ${revalidated.target}.',
        );

      case DesktopToolName.searchWeb:
        final res = await _api.post('/v1/research/search', body: revalidated.arguments);
        return DesktopActionResult(
          executed: true,
          approved: true,
          message: 'Retrieved web search results.',
          data: res,
        );

      case DesktopToolName.summarizeSelectedContent:
        return DesktopActionResult(
          executed: true,
          approved: true,
          message: 'Content ready for summary.',
          data: revalidated.arguments['content'],
        );

      case DesktopToolName.mediaControl:
        final raw = revalidated.arguments['action'] as String;
        final actionEnum = MediaControlAction.values.firstWhere((e) => e.name == raw);
        await _native.sendMediaAction(actionEnum);
        return DesktopActionResult(
          executed: true,
          approved: true,
          message: 'Executed media action: $raw.',
        );

      case DesktopToolName.captureScreenshot:
        final path = await _native.captureScreenshot();
        return DesktopActionResult(
          executed: true,
          approved: true,
          message: 'Screenshot saved to $path',
          data: path,
        );

      case DesktopToolName.applyWindowSnapPreset:
        final res = await _native.applyWindowSnapPreset(
          WindowSnapPreset(
            id: revalidated.arguments['presetId'] as String,
            name: revalidated.arguments['name'] as String,
            zone: WindowSnapZone(
              xFraction: (revalidated.arguments['xFraction'] as num).toDouble(),
              yFraction: (revalidated.arguments['yFraction'] as num).toDouble(),
              widthFraction: (revalidated.arguments['widthFraction'] as num).toDouble(),
              heightFraction: (revalidated.arguments['heightFraction'] as num).toDouble(),
            ),
          ),
        );
        final ok = res.status == NativeCapabilityStatus.available;
        return DesktopActionResult(
          executed: ok,
          approved: true,
          message: ok
              ? 'Applied snap preset "${revalidated.target}".'
              : (res.message ?? 'Window snap unavailable (${res.status.name}).'),
        );

      case DesktopToolName.launchAppProfile:
        final targets = revalidated.arguments['targets'] as List<Map<String, String>>;
        var launched = 0;
        for (final t in targets) {
          final ok = await _native.launchTarget(
            type: t['type'] ?? 'app',
            target: t['target'] ?? '',
          );
          if (ok) launched++;
        }
        return DesktopActionResult(
          executed: launched > 0,
          approved: true,
          message: 'Launched $launched/${targets.length} target(s) from "${revalidated.target}".',
        );

      case DesktopToolName.switchVirtualDesktop:
        final status = await _native.switchVirtualDesktop(
          revalidated.arguments['index'] as int,
        );
        final ok = status == NativeCapabilityStatus.available;
        return DesktopActionResult(
          executed: ok,
          approved: true,
          message: ok
              ? 'Switched to ${revalidated.target}.'
              : 'Virtual desktop switching is unavailable on this Windows build.',
        );

      case DesktopToolName.setFocusAssist:
        final rawMode = revalidated.arguments['mode'] as String;
        final mode = FocusAssistMode.values.firstWhere(
          (m) => m.name == rawMode,
          orElse: () => FocusAssistMode.unknown,
        );
        final res = await _native.setFocusAssist(mode);
        final ok = res.status == NativeCapabilityStatus.available;
        return DesktopActionResult(
          executed: ok,
          approved: true,
          message: ok
              ? 'Focus Assist set to $rawMode.'
              : (res.message ?? 'Focus Assist unavailable.'),
        );

      case DesktopToolName.setDisplaySetting:
        if (revalidated.arguments.containsKey('brightnessPercent')) {
          final res = await _native.setDisplayBrightness(
            revalidated.arguments['brightnessPercent'] as int,
          );
          final ok = res.status == NativeCapabilityStatus.available;
          return DesktopActionResult(
            executed: ok,
            approved: true,
            message: ok
                ? 'Display brightness updated.'
                : (res.message ?? 'Brightness control unavailable.'),
          );
        }
        final res = await _native.setNightLight(
          revalidated.arguments['nightLightEnabled'] as bool,
        );
        final ok = res.status == NativeCapabilityStatus.available;
        return DesktopActionResult(
          executed: ok,
          approved: true,
          message: ok
              ? 'Night Light updated.'
              : (res.message ?? 'Night Light control unavailable.'),
        );

      case DesktopToolName.controlAmbientMixer:
        if (_onAmbientMixerAction == null) {
          return const DesktopActionResult(
            executed: false,
            approved: true,
            message: 'Ambient mixer handler is not attached.',
          );
        }
        await _onAmbientMixerAction(revalidated.arguments);
        return DesktopActionResult(
          executed: true,
          approved: true,
          message: 'Ambient mixer action applied: ${revalidated.target}.',
        );

      case DesktopToolName.draftWhatsappMessage:
        final uri = DesktopToolValidator.buildWhatsappSendUri(
          message: revalidated.arguments['message'] as String,
          phone: revalidated.arguments['phone'] as String?,
        );
        final ok = await _native.launchTarget(
          type: 'whatsapp_uri',
          target: uri,
        );
        return DesktopActionResult(
          executed: ok,
          approved: true,
          message: ok
              ? 'Opened WhatsApp with pre-filled message. Review and press Send.'
              : 'Could not open WhatsApp. Ensure WhatsApp Desktop is installed.',
          data: uri,
        );
    }
  }
}
