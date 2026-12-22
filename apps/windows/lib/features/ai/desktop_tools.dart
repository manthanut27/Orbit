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
  captureScreenshot('capture_screenshot');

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

  const ProposedDesktopAction({
    required this.tool,
    required this.summary,
    required this.target,
    required this.arguments,
    required this.modifiesDataOrCaptures,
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
  static ProposedDesktopAction validateProposal(String rawToolName, Map<String, dynamic> args) {
    final tool = DesktopToolName.fromWire(rawToolName);
    if (tool == null) {
      throw ArgumentError('Tool "$rawToolName" is not in the allowlist.');
    }

    switch (tool) {
      case DesktopToolName.openApplication:
        final target = (args['target'] as String?)?.trim() ?? '';
        if (target.isEmpty || target.contains('..')) {
          throw ArgumentError('Invalid application target.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Open application or shortcut',
          target: target,
          arguments: {'target': target, 'type': args['type'] ?? 'app'},
          modifiesDataOrCaptures: false,
        );

      case DesktopToolName.searchFiles:
        final folder = (args['folderPath'] as String?)?.trim() ?? '';
        final query = (args['query'] as String?)?.trim() ?? '';
        if (folder.isEmpty || folder.contains('..')) {
          throw ArgumentError('A valid approved folder path is required.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Search files in folder',
          target: folder,
          arguments: {'folderPath': folder, 'query': query},
          modifiesDataOrCaptures: false,
        );

      case DesktopToolName.readSelectedFile:
        final filePath = (args['filePath'] as String?)?.trim() ?? '';
        if (filePath.isEmpty || filePath.contains('..')) {
          throw ArgumentError('Invalid file path.');
        }
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Read selected local file',
          target: filePath,
          arguments: {'filePath': filePath},
          modifiesDataOrCaptures: false,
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
        );

      case DesktopToolName.captureScreenshot:
        return ProposedDesktopAction(
          tool: tool,
          summary: 'Capture primary display screenshot to local Captures folder',
          target: 'Primary Display',
          arguments: const {},
          modifiesDataOrCaptures: true,
        );
    }
  }
}

class DesktopActionExecutor {
  final WindowsNativeBridge _native;
  final OrbitApiClient _api;
  final Future<void> Function(String title, String priority) _onCreateTask;
  final Future<void> Function(Map<String, dynamic> args) _onUpdateTask;

  DesktopActionExecutor({
    required WindowsNativeBridge native,
    required OrbitApiClient api,
    required Future<void> Function(String title, String priority) onCreateTask,
    required Future<void> Function(Map<String, dynamic> args) onUpdateTask,
  })  : _native = native,
        _api = api,
        _onCreateTask = onCreateTask,
        _onUpdateTask = onUpdateTask;

  /// Executes an action ONLY after explicit user approval (approved == true).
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

    // Revalidate at execution time to prevent TOCTOU issues
    final revalidated = DesktopToolValidator.validateProposal(
      action.tool.wireName,
      action.arguments,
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
    }
  }
}
