import 'dart:async';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_tokens.dart';

class TasksWidget extends ConsumerStatefulWidget {
  const TasksWidget({super.key});

  @override
  ConsumerState<TasksWidget> createState() => _TasksWidgetState();
}

class _TasksWidgetState extends ConsumerState<TasksWidget> {
  final _ctrl = TextEditingController();
  String _priority = 'medium';

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  Color _priorityColor(String p) => switch (p) {
        'high' || 'urgent' => OrbitTokens.statusError,
        'medium' => OrbitTokens.accentPrimary,
        _ => OrbitTokens.textMuted,
      };

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(tasksProvider);
    final doneCount = tasks.where((t) => t['status'] == 'done').length;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                style: const TextStyle(fontSize: 13, color: OrbitTokens.textPrimary),
                decoration: InputDecoration(
                  hintText: 'Add a task...',
                  hintStyle: const TextStyle(fontSize: 12.5, color: OrbitTokens.textMuted),
                  isDense: true,
                  filled: true,
                  fillColor: OrbitTokens.bgScrim,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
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
                    borderSide: const BorderSide(color: OrbitTokens.accentPrimary, width: 1.4),
                  ),
                ),
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) {
                    ref.read(tasksProvider.notifier).addTask(v.trim(), priority: _priority);
                    _ctrl.clear();
                  }
                },
              ),
            ),
            const SizedBox(width: 6),
            Container(
              height: 36,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: OrbitTokens.bgElevated,
                borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                border: Border.all(color: OrbitTokens.borderHairline),
              ),
              child: Center(
                child: DropdownButton<String>(
                  value: _priority,
                  isDense: true,
                  underline: const SizedBox.shrink(),
                  dropdownColor: OrbitTokens.bgCard,
                  items: const [
                    DropdownMenuItem(value: 'low', child: Text('Low', style: TextStyle(fontSize: 11))),
                    DropdownMenuItem(value: 'medium', child: Text('Med', style: TextStyle(fontSize: 11))),
                    DropdownMenuItem(value: 'high', child: Text('High', style: TextStyle(fontSize: 11))),
                  ],
                  onChanged: (v) => setState(() => _priority = v ?? 'medium'),
                ),
              ),
            ),
          ],
        ),
        if (tasks.isNotEmpty) ...[
          const SizedBox(height: 8),
          Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: OrbitTokens.statusDone.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
                  border: Border.all(color: OrbitTokens.statusDone.withValues(alpha: 0.35)),
                ),
                child: Text(
                  '$doneCount/${tasks.length} Done',
                  style: OrbitTokens.tabularStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                    color: OrbitTokens.statusDone,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
                  child: LinearProgressIndicator(
                    value: tasks.isEmpty ? 0 : doneCount / tasks.length,
                    minHeight: 3,
                    backgroundColor: OrbitTokens.borderHairline,
                    valueColor: const AlwaysStoppedAnimation<Color>(OrbitTokens.statusDone),
                  ),
                ),
              ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Expanded(
          child: tasks.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.task_alt_outlined, size: 22, color: OrbitTokens.textMuted),
                      SizedBox(height: 6),
                      Text(
                        'No tasks yet. Add one above.',
                        style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: tasks.length,
                  itemBuilder: (_, i) {
                    final t = tasks[i];
                    final done = t['status'] == 'done';
                    final priority = (t['priority'] as String?) ?? 'medium';
                    return Container(
                      margin: const EdgeInsets.only(bottom: 4),
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: OrbitTokens.bgElevated.withValues(alpha: 0.65),
                        borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                        border: Border.all(color: OrbitTokens.borderHairline),
                      ),
                      child: Row(
                        children: [
                          Checkbox(
                            value: done,
                            visualDensity: VisualDensity.compact,
                            activeColor: OrbitTokens.accentPrimary,
                            checkColor: Colors.black,
                            side: const BorderSide(color: OrbitTokens.borderStrong),
                            onChanged: (_) => ref.read(tasksProvider.notifier).toggleTask(t),
                          ),
                          Container(
                            width: 6,
                            height: 6,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: done ? OrbitTokens.statusDone : _priorityColor(priority),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              (t['title'] as String?) ?? '',
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w500,
                                decoration: done ? TextDecoration.lineThrough : null,
                                color: done ? OrbitTokens.textMuted : OrbitTokens.textPrimary,
                              ),
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.delete_outline, size: 15, color: OrbitTokens.textMuted),
                            onPressed: () => ref.read(tasksProvider.notifier).deleteTask(t['id'] as String),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class FocusWidget extends ConsumerStatefulWidget {
  const FocusWidget({super.key});

  @override
  ConsumerState<FocusWidget> createState() => _FocusWidgetState();
}

class _FocusWidgetState extends ConsumerState<FocusWidget> {
  static const _uuid = Uuid();
  String _mode = 'pomodoro'; // pomodoro | stopwatch | countdown
  int _pomodoroMinutes = 25;
  int _seconds = 25 * 60;
  bool _running = false;
  DateTime? _startedAt;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  void _startStop() {
    if (_running) {
      _timer?.cancel();
      setState(() => _running = false);
      return;
    }
    _startedAt ??= DateTime.now().toUtc();
    setState(() => _running = true);
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      setState(() {
        if (_mode == 'stopwatch') {
          _seconds++;
        } else {
          if (_seconds > 0) {
            _seconds--;
          } else {
            _completeSession();
          }
        }
      });
    });
  }

  void _completeSession() {
    _timer?.cancel();
    final id = _uuid.v4();
    final planned = _mode == 'stopwatch' ? null : _pomodoroMinutes * 60;
    final actual = _mode == 'stopwatch' ? _seconds : ((planned ?? 0) - _seconds).clamp(0, 86400);
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'focus_session',
      entityId: id,
      operation: 'upsert',
      entityData: {
        'id': id,
        'session_type': _mode == 'pomodoro' ? 'pomodoro' : _mode,
        'planned_seconds': planned,
        'actual_seconds': actual,
        'started_at': (_startedAt ?? DateTime.now().toUtc()).toIso8601String(),
        'ended_at': DateTime.now().toUtc().toIso8601String(),
        'status': 'completed',
      },
    );
    ref.read(syncProvider.notifier).refreshPending();
    setState(() {
      _running = false;
      _startedAt = null;
      _seconds = _mode == 'stopwatch' ? 0 : _pomodoroMinutes * 60;
    });
  }

  void _reset() {
    _timer?.cancel();
    setState(() {
      _running = false;
      _startedAt = null;
      _seconds = _mode == 'stopwatch' ? 0 : _pomodoroMinutes * 60;
    });
  }

  String _format(int total) {
    final m = (total ~/ 60).toString().padLeft(2, '0');
    final s = (total % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  double _progressValue() {
    if (_mode == 'stopwatch') return (_seconds % 60) / 60.0;
    final total = _pomodoroMinutes * 60;
    if (total <= 0) return 0;
    return (_seconds / total).clamp(0.0, 1.0);
  }

  @override
  Widget build(BuildContext context) {
    final modeBadge = switch (_mode) {
      'stopwatch' => 'Stopwatch',
      'countdown' => 'Timer · ${_pomodoroMinutes}m',
      _ => 'Deep Work · ${_pomodoroMinutes}m',
    };

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<String>(
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            selectedBackgroundColor: OrbitTokens.accentSubtle,
            selectedForegroundColor: OrbitTokens.accentPrimary,
            side: const BorderSide(color: OrbitTokens.borderHairline),
          ),
          segments: const [
            ButtonSegment(value: 'pomodoro', label: Text('Focus', style: TextStyle(fontSize: 11))),
            ButtonSegment(value: 'stopwatch', label: Text('Watch', style: TextStyle(fontSize: 11))),
            ButtonSegment(value: 'countdown', label: Text('Timer', style: TextStyle(fontSize: 11))),
          ],
          selected: {_mode},
          onSelectionChanged: (sel) {
            _timer?.cancel();
            setState(() {
              _mode = sel.first;
              _running = false;
              _startedAt = null;
              _seconds = _mode == 'stopwatch' ? 0 : _pomodoroMinutes * 60;
            });
          },
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: OrbitTokens.bgScrim,
            borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
            border: Border.all(
              color: _running
                  ? OrbitTokens.accentPrimary.withValues(alpha: 0.45)
                  : OrbitTokens.borderHairline,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      modeBadge,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: OrbitTokens.accentBright,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      _format(_seconds),
                      style: OrbitTokens.tabularStyle(
                        fontSize: 32,
                        fontWeight: FontWeight.w600,
                        letterSpacing: -0.8,
                        height: 1.05,
                      ),
                    ),
                  ],
                ),
              ),
              SizedBox(
                width: 48,
                height: 48,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox.expand(
                      child: CircularProgressIndicator(
                        value: _progressValue(),
                        strokeWidth: 4,
                        strokeCap: StrokeCap.round,
                        backgroundColor: OrbitTokens.borderHairline,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          _running ? OrbitTokens.accentBright : OrbitTokens.accentPrimary,
                        ),
                      ),
                    ),
                    Icon(
                      _mode == 'stopwatch'
                          ? Icons.timer_outlined
                          : (_running ? Icons.bolt : Icons.hourglass_bottom_rounded),
                      size: 16,
                      color: OrbitTokens.accentPrimary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (_mode != 'stopwatch')
          Row(
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 26),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  side: const BorderSide(color: OrbitTokens.borderHairline),
                ),
                onPressed: _running || _pomodoroMinutes <= 5
                    ? null
                    : () => setState(() {
                          _pomodoroMinutes -= 5;
                          _seconds = _pomodoroMinutes * 60;
                        }),
                child: const Text('-5m', style: TextStyle(fontSize: 11)),
              ),
              const SizedBox(width: 6),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 26),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
                  side: const BorderSide(color: OrbitTokens.borderHairline),
                ),
                onPressed: _running || _pomodoroMinutes >= 90
                    ? null
                    : () => setState(() {
                          _pomodoroMinutes += 5;
                          _seconds = _pomodoroMinutes * 60;
                        }),
                child: const Text('+5m', style: TextStyle(fontSize: 11)),
              ),
              const Spacer(),
              Text(
                _running ? 'In progress' : 'Ready',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: _running ? OrbitTokens.statusWorking : OrbitTokens.textMuted,
                ),
              ),
            ],
          ),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _startStop,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 34),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: OrbitTokens.accentPrimary,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                  ),
                ),
                icon: Icon(_running ? Icons.pause : Icons.play_arrow, size: 16),
                label: Text(_running ? 'Pause' : 'Start'),
              ),
            ),
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: _reset,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 34),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: OrbitTokens.textPrimary,
                side: const BorderSide(color: OrbitTokens.borderStrong),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                ),
              ),
              child: const Text('Reset'),
            ),
            if (_startedAt != null) ...[
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Complete & Save Session',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.check_circle_outline, color: OrbitTokens.statusDone),
                onPressed: _completeSession,
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class NotesWidget extends ConsumerStatefulWidget {
  const NotesWidget({super.key});

  @override
  ConsumerState<NotesWidget> createState() => _NotesWidgetState();
}

class _NotesWidgetState extends ConsumerState<NotesWidget> {
  final _titleCtrl = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _titleCtrl.dispose();
    super.dispose();
  }

  InputDecoration _obsidianInput(String hint, {Widget? prefixIcon}) => InputDecoration(
        hintText: hint,
        hintStyle: const TextStyle(fontSize: 12, color: OrbitTokens.textMuted),
        prefixIcon: prefixIcon,
        isDense: true,
        filled: true,
        fillColor: OrbitTokens.bgScrim,
        contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
    final notes = ref.watch(notesProvider).where((n) {
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return ((n['title'] as String?) ?? '').toLowerCase().contains(q) ||
          ((n['body'] as String?) ?? '').toLowerCase().contains(q);
    }).toList();

    return Column(
      children: [
        TextField(
          style: const TextStyle(fontSize: 12),
          decoration: _obsidianInput(
            'Search notes...',
            prefixIcon: const Icon(Icons.search, size: 15, color: OrbitTokens.textMuted),
          ),
          onChanged: (v) => setState(() => _search = v),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _titleCtrl,
                minLines: 1,
                maxLines: 3,
                style: const TextStyle(fontSize: 14, height: 1.35),
                decoration: _obsidianInput('Write a quick note...'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              style: IconButton.styleFrom(
                backgroundColor: OrbitTokens.accentPrimary,
                foregroundColor: Colors.black,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                ),
              ),
              icon: const Icon(Icons.add, size: 18),
              onPressed: () {
                if (_titleCtrl.text.trim().isEmpty) return;
                ref.read(notesProvider.notifier).saveNote(
                      title: _titleCtrl.text.trim(),
                      body: '',
                    );
                _titleCtrl.clear();
              },
            ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: notes.isEmpty
              ? const Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.note_alt_outlined, size: 22, color: OrbitTokens.textMuted),
                      SizedBox(height: 6),
                      Text(
                        'No notes yet.',
                        style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
                      ),
                    ],
                  ),
                )
              : ListView.builder(
                  itemCount: notes.length,
                  itemBuilder: (_, i) {
                    final n = notes[i];
                    return Container(
                      margin: const EdgeInsets.only(bottom: 5),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      decoration: BoxDecoration(
                        color: OrbitTokens.bgElevated.withValues(alpha: 0.72),
                        borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                        border: Border.all(color: OrbitTokens.borderHairline),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  (n['title'] as String?)?.isNotEmpty == true
                                      ? n['title'] as String
                                      : 'Untitled',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500),
                                ),
                                if (((n['body'] as String?) ?? '').isNotEmpty)
                                  Text(
                                    (n['body'] as String?) ?? '',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
                                  ),
                              ],
                            ),
                          ),
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            icon: const Icon(Icons.delete_outline, size: 15, color: OrbitTokens.textMuted),
                            onPressed: () => ref.read(notesProvider.notifier).deleteNote(n['id'] as String),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
