import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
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

  @override
  Widget build(BuildContext context) {
    final tasks = ref.watch(tasksProvider);
    return Column(
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _ctrl,
                decoration: const InputDecoration(hintText: 'Add a task...', isDense: true),
                onSubmitted: (v) {
                  if (v.trim().isNotEmpty) {
                    ref.read(tasksProvider.notifier).addTask(v.trim(), priority: _priority);
                    _ctrl.clear();
                  }
                },
              ),
            ),
            const SizedBox(width: 6),
            DropdownButton<String>(
              value: _priority,
              underline: const SizedBox.shrink(),
              items: const [
                DropdownMenuItem(value: 'low', child: Text('Low', style: TextStyle(fontSize: 12))),
                DropdownMenuItem(value: 'medium', child: Text('Med', style: TextStyle(fontSize: 12))),
                DropdownMenuItem(value: 'high', child: Text('High', style: TextStyle(fontSize: 12))),
              ],
              onChanged: (v) => setState(() => _priority = v ?? 'medium'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: tasks.isEmpty
              ? const Center(
                  child: Text('No tasks yet. Add one above.', style: TextStyle(color: OrbitTokens.textSecondary)),
                )
              : ListView.builder(
                  itemCount: tasks.length,
                  itemBuilder: (_, i) {
                    final t = tasks[i];
                    final done = t['status'] == 'done';
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      leading: Checkbox(
                        value: done,
                        onChanged: (_) => ref.read(tasksProvider.notifier).toggleTask(t),
                      ),
                      title: Text(
                        (t['title'] as String?) ?? '',
                        style: TextStyle(
                          fontSize: 13,
                          decoration: done ? TextDecoration.lineThrough : null,
                          color: done ? OrbitTokens.textMuted : OrbitTokens.textPrimary,
                        ),
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, size: 16),
                        onPressed: () => ref.read(tasksProvider.notifier).deleteTask(t['id'] as String),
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

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        SegmentedButton<String>(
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
        Text(
          _format(_seconds),
          style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w700, fontFeatures: [FontFeature.tabularFigures()]),
        ),
        if (_mode != 'stopwatch')
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              IconButton(
                icon: const Icon(Icons.remove, size: 16),
                onPressed: _running || _pomodoroMinutes <= 5
                    ? null
                    : () => setState(() {
                          _pomodoroMinutes -= 5;
                          _seconds = _pomodoroMinutes * 60;
                        }),
              ),
              Text('$_pomodoroMinutes min', style: const TextStyle(fontSize: 12, color: OrbitTokens.textSecondary)),
              IconButton(
                icon: const Icon(Icons.add, size: 16),
                onPressed: _running || _pomodoroMinutes >= 90
                    ? null
                    : () => setState(() {
                          _pomodoroMinutes += 5;
                          _seconds = _pomodoroMinutes * 60;
                        }),
              ),
            ],
          ),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            FilledButton.icon(
              onPressed: _startStop,
              icon: Icon(_running ? Icons.pause : Icons.play_arrow, size: 16),
              label: Text(_running ? 'Pause' : 'Start'),
            ),
            const SizedBox(width: 8),
            OutlinedButton(onPressed: _reset, child: const Text('Reset')),
            if (_startedAt != null) ...[
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'Complete & Save Session',
                icon: const Icon(Icons.check_circle_outline, color: OrbitTokens.accentSuccess),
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
  final _bodyCtrl = TextEditingController();
  String _search = '';

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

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
          decoration: const InputDecoration(hintText: 'Search notes...', prefixIcon: Icon(Icons.search, size: 16), isDense: true),
          onChanged: (v) => setState(() => _search = v),
        ),
        const SizedBox(height: 6),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _titleCtrl,
                decoration: const InputDecoration(hintText: 'Quick note title...', isDense: true),
              ),
            ),
            const SizedBox(width: 6),
            IconButton.filled(
              icon: const Icon(Icons.add, size: 16),
              onPressed: () {
                if (_titleCtrl.text.trim().isEmpty && _bodyCtrl.text.trim().isEmpty) return;
                ref.read(notesProvider.notifier).saveNote(
                      title: _titleCtrl.text.trim(),
                      body: _bodyCtrl.text.trim(),
                    );
                _titleCtrl.clear();
                _bodyCtrl.clear();
              },
            ),
          ],
        ),
        const SizedBox(height: 6),
        Expanded(
          child: notes.isEmpty
              ? const Center(child: Text('No notes.', style: TextStyle(color: OrbitTokens.textSecondary)))
              : ListView.builder(
                  itemCount: notes.length,
                  itemBuilder: (_, i) {
                    final n = notes[i];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text((n['title'] as String?)?.isNotEmpty == true ? n['title'] as String : 'Untitled'),
                      subtitle: Text((n['body'] as String?) ?? '', maxLines: 1, overflow: TextOverflow.ellipsis),
                      trailing: IconButton(
                        icon: const Icon(Icons.delete_outline, size: 16),
                        onPressed: () => ref.read(notesProvider.notifier).deleteNote(n['id'] as String),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}
