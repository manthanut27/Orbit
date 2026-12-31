import 'package:flutter_riverpod/flutter_riverpod.dart';

/// A single in-memory clipboard history entry for the Orbit Island.
///
/// Strictly in-memory only: never persisted to disk/SQLite, never logged,
/// and never transmitted over the network (see `AGENTS.md`).
class LedgeClipItem {
  final String id;
  final String text;
  final bool pinned;
  final DateTime copiedAt;

  const LedgeClipItem({
    required this.id,
    required this.text,
    required this.copiedAt,
    this.pinned = false,
  });

  LedgeClipItem copyWith({
    String? id,
    String? text,
    bool? pinned,
    DateTime? copiedAt,
  }) {
    return LedgeClipItem(
      id: id ?? this.id,
      text: text ?? this.text,
      pinned: pinned ?? this.pinned,
      copiedAt: copiedAt ?? this.copiedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LedgeClipItem &&
          other.id == id &&
          other.text == text &&
          other.pinned == pinned &&
          other.copiedAt == copiedAt;

  @override
  int get hashCode => Object.hash(id, text, pinned, copiedAt);
}

/// Strictly in-memory Riverpod store for Ledge clipboard history.
///
/// Holds up to [maxUnpinnedItems] unpinned entries (pinned items are preserved),
/// deduplicates identical consecutive text, and performs zero I/O or logging.
class LedgeClipboardNotifier extends Notifier<List<LedgeClipItem>> {
  static const int maxUnpinnedItems = 20;

  int _sequence = 0;

  @override
  List<LedgeClipItem> build() => const [];

  /// Captures [text] into the in-memory clipboard list.
  ///
  /// Ignores empty/whitespace-only values and identical consecutive text.
  void capture(String text) {
    if (text.trim().isEmpty) return;

    // Dedupe against the most recently captured item (by copiedAt / head).
    if (state.isNotEmpty) {
      final latest = state.reduce(
        (a, b) => a.copiedAt.isAfter(b.copiedAt) ? a : b,
      );
      if (latest.text == text) return;
    }

    _sequence += 1;
    final entry = LedgeClipItem(
      id: 'clip-$_sequence-${DateTime.now().microsecondsSinceEpoch}',
      text: text,
      copiedAt: DateTime.now(),
    );

    final pinned = state.where((i) => i.pinned).toList(growable: false);
    final unpinned = [
      entry,
      ...state.where((i) => !i.pinned),
    ];
    final cappedUnpinned = unpinned.length > maxUnpinnedItems
        ? unpinned.sublist(0, maxUnpinnedItems)
        : unpinned;

    state = List.unmodifiable([...pinned, ...cappedUnpinned]);
  }

  /// Removes the clipboard item with matching [id].
  void remove(String id) {
    state = List.unmodifiable(state.where((item) => item.id != id));
  }

  /// Toggles the pinned state for the clipboard item with matching [id].
  void togglePin(String id) {
    final updated = [
      for (final item in state)
        if (item.id == id) item.copyWith(pinned: !item.pinned) else item,
    ];
    final pinned = updated.where((i) => i.pinned);
    final unpinned = updated.where((i) => !i.pinned);
    state = List.unmodifiable([...pinned, ...unpinned]);
  }

  /// Removes all unpinned items while preserving pinned entries.
  void clearUnpinned() {
    state = List.unmodifiable(state.where((item) => item.pinned));
  }
}

final ledgeClipboardProvider =
    NotifierProvider<LedgeClipboardNotifier, List<LedgeClipItem>>(
  LedgeClipboardNotifier.new,
);
