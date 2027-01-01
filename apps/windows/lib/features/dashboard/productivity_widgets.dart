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

class FocusTimerState {
  final String mode; // pomodoro | stopwatch | countdown
  final int pomodoroMinutes;
  final int seconds;
  final bool running;
  final DateTime? startedAt;

  const FocusTimerState({
    this.mode = 'pomodoro',
    this.pomodoroMinutes = 25,
    this.seconds = 25 * 60,
    this.running = false,
    this.startedAt,
  });

  bool get isActive => running || startedAt != null;

  String get shortLabel => switch (mode) {
        'stopwatch' => 'Watch',
        'countdown' => 'Timer',
        _ => 'Focus',
      };

  String get modeBadge => switch (mode) {
        'stopwatch' => 'Stopwatch',
        'countdown' => 'Timer · ${pomodoroMinutes}m',
        _ => 'Deep Work · ${pomodoroMinutes}m',
      };

  String get formattedTime {
    final m = (seconds ~/ 60).toString().padLeft(2, '0');
    final s = (seconds % 60).toString().padLeft(2, '0');
    return '$m:$s';
  }

  double get progressValue {
    if (mode == 'stopwatch') return (seconds % 60) / 60.0;
    final total = pomodoroMinutes * 60;
    if (total <= 0) return 0;
    return (seconds / total).clamp(0.0, 1.0);
  }

  FocusTimerState copyWith({
    String? mode,
    int? pomodoroMinutes,
    int? seconds,
    bool? running,
    DateTime? startedAt,
    bool clearStartedAt = false,
  }) =>
      FocusTimerState(
        mode: mode ?? this.mode,
        pomodoroMinutes: pomodoroMinutes ?? this.pomodoroMinutes,
        seconds: seconds ?? this.seconds,
        running: running ?? this.running,
        startedAt: clearStartedAt ? null : (startedAt ?? this.startedAt),
      );
}

final focusTimerProvider =
    NotifierProvider<FocusTimerNotifier, FocusTimerState>(
  FocusTimerNotifier.new,
);

/// App-lifetime Focus / Watch / Timer controller so sessions keep ticking
/// even when the Dashboard closes or collapses into the top-edge island.
class FocusTimerNotifier extends Notifier<FocusTimerState> {
  static const _uuid = Uuid();
  Timer? _timer;

  @override
  FocusTimerState build() {
    ref.onDispose(() => _timer?.cancel());
    return const FocusTimerState();
  }

  void selectMode(String mode) {
    _timer?.cancel();
    state = state.copyWith(
      mode: mode,
      running: false,
      clearStartedAt: true,
      seconds: mode == 'stopwatch' ? 0 : state.pomodoroMinutes * 60,
    );
  }

  void adjustMinutes(int delta) {
    if (state.running || state.mode == 'stopwatch') return;
    final next = (state.pomodoroMinutes + delta).clamp(5, 90);
    state = state.copyWith(
      pomodoroMinutes: next,
      seconds: next * 60,
    );
  }

  void toggleStartStop() {
    if (state.running) {
      _timer?.cancel();
      state = state.copyWith(running: false);
      return;
    }
    state = state.copyWith(
      running: true,
      startedAt: state.startedAt ?? DateTime.now().toUtc(),
    );
    _timer?.cancel();
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!state.running) return;
      if (state.mode == 'stopwatch') {
        state = state.copyWith(seconds: state.seconds + 1);
      } else if (state.seconds > 0) {
        state = state.copyWith(seconds: state.seconds - 1);
      } else {
        completeSession();
      }
    });
  }

  void completeSession() {
    _timer?.cancel();
    final id = _uuid.v4();
    final planned = state.mode == 'stopwatch' ? null : state.pomodoroMinutes * 60;
    final actual = state.mode == 'stopwatch'
        ? state.seconds
        : ((planned ?? 0) - state.seconds).clamp(0, 86400);
    ref.read(localDbProvider).writeEntityAndEnqueue(
      entityType: 'focus_session',
      entityId: id,
      operation: 'upsert',
      entityData: {
        'id': id,
        'session_type': state.mode == 'pomodoro' ? 'pomodoro' : state.mode,
        'planned_seconds': planned,
        'actual_seconds': actual,
        'started_at': (state.startedAt ?? DateTime.now().toUtc()).toIso8601String(),
        'ended_at': DateTime.now().toUtc().toIso8601String(),
        'status': 'completed',
      },
    );
    ref.read(syncProvider.notifier).refreshPending();
    state = state.copyWith(
      running: false,
      clearStartedAt: true,
      seconds: state.mode == 'stopwatch' ? 0 : state.pomodoroMinutes * 60,
    );
  }

  void reset() {
    _timer?.cancel();
    state = state.copyWith(
      running: false,
      clearStartedAt: true,
      seconds: state.mode == 'stopwatch' ? 0 : state.pomodoroMinutes * 60,
    );
  }
}

class FocusWidget extends ConsumerWidget {
  const FocusWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final timer = ref.watch(focusTimerProvider);
    final notifier = ref.read(focusTimerProvider.notifier);

    return Column(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SegmentedButton<String>(
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            selectedBackgroundColor: OrbitTokens.accentSubtle,
            selectedForegroundColor: OrbitTokens.accentPrimary,
            side: const BorderSide(color: OrbitTokens.borderHairline),
          ),
          segments: const [
            ButtonSegment(
              value: 'pomodoro',
              label: Text('Focus', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
            ),
            ButtonSegment(
              value: 'stopwatch',
              label: Text('Watch', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
            ),
            ButtonSegment(
              value: 'countdown',
              label: Text('Timer', maxLines: 1, softWrap: false, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600)),
            ),
          ],
          selected: {timer.mode},
          onSelectionChanged: (sel) => notifier.selectMode(sel.first),
        ),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: OrbitTokens.bgScrim,
            borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
            border: Border.all(
              color: timer.running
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
                      timer.modeBadge,
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        color: OrbitTokens.accentBright,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      timer.formattedTime,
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
                        value: timer.progressValue,
                        strokeWidth: 4,
                        strokeCap: StrokeCap.round,
                        backgroundColor: OrbitTokens.borderHairline,
                        valueColor: AlwaysStoppedAnimation<Color>(
                          timer.running ? OrbitTokens.accentBright : OrbitTokens.accentPrimary,
                        ),
                      ),
                    ),
                    Icon(
                      timer.mode == 'stopwatch'
                          ? Icons.timer_outlined
                          : (timer.running ? Icons.bolt : Icons.hourglass_bottom_rounded),
                      size: 16,
                      color: OrbitTokens.accentPrimary,
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (timer.mode != 'stopwatch')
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
                onPressed: timer.running || timer.pomodoroMinutes <= 5
                    ? null
                    : () => notifier.adjustMinutes(-5),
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
                onPressed: timer.running || timer.pomodoroMinutes >= 90
                    ? null
                    : () => notifier.adjustMinutes(5),
                child: const Text('+5m', style: TextStyle(fontSize: 11)),
              ),
              const Spacer(),
              Text(
                timer.running ? 'In progress' : (timer.startedAt != null ? 'Paused' : 'Ready'),
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w500,
                  color: timer.running ? OrbitTokens.statusWorking : OrbitTokens.textMuted,
                ),
              ),
            ],
          ),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: FilledButton.icon(
                onPressed: notifier.toggleStartStop,
                style: FilledButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  minimumSize: const Size(0, 34),
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  backgroundColor: OrbitTokens.accentPrimary,
                  foregroundColor: Colors.black,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                  ),
                ),
                icon: Icon(timer.running ? Icons.pause : Icons.play_arrow, size: 15),
                label: Text(
                  timer.running ? 'Pause' : 'Start',
                  maxLines: 1,
                  softWrap: false,
                ),
              ),
            ),
            const SizedBox(width: 6),
            OutlinedButton(
              onPressed: notifier.reset,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                minimumSize: const Size(0, 34),
                padding: const EdgeInsets.symmetric(horizontal: 10),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                foregroundColor: OrbitTokens.textPrimary,
                side: const BorderSide(color: OrbitTokens.borderStrong),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                ),
              ),
              child: const Text('Reset', maxLines: 1, softWrap: false),
            ),
            if (timer.startedAt != null) ...[
              const SizedBox(width: 2),
              IconButton(
                tooltip: 'Complete & Save Session',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                padding: EdgeInsets.zero,
                icon: const Icon(Icons.check_circle_outline, size: 18, color: OrbitTokens.statusDone),
                onPressed: notifier.completeSession,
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
