import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

/// An in-memory reference to a user file pinned or dropped into the Ledge Tray.
///
/// Orbit stores only the path link in memory — it never copies, moves, reads,
/// or modifies the referenced file.
class LedgeTrayItem {
  final String path;
  final String name;
  final String extension;
  final bool pinned;
  final DateTime addedAt;

  const LedgeTrayItem({
    required this.path,
    required this.name,
    required this.extension,
    required this.addedAt,
    this.pinned = false,
  });

  LedgeTrayItem copyWith({
    String? path,
    String? name,
    String? extension,
    bool? pinned,
    DateTime? addedAt,
  }) {
    return LedgeTrayItem(
      path: path ?? this.path,
      name: name ?? this.name,
      extension: extension ?? this.extension,
      pinned: pinned ?? this.pinned,
      addedAt: addedAt ?? this.addedAt,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is LedgeTrayItem &&
          other.path == path &&
          other.name == name &&
          other.extension == extension &&
          other.pinned == pinned &&
          other.addedAt == addedAt;

  @override
  int get hashCode => Object.hash(path, name, extension, pinned, addedAt);
}

/// Strictly in-memory Riverpod store for Orbit Island Tray file links.
class LedgeTrayNotifier extends Notifier<List<LedgeTrayItem>> {
  @override
  List<LedgeTrayItem> build() => const [];

  /// Adds a file path link (in-memory only). Deduplicates existing paths
  /// case-insensitively to match Windows filesystem semantics.
  void addPath(String rawPath) {
    final trimmed = rawPath.trim();
    if (trimmed.isEmpty) return;

    final normalized = p.normalize(trimmed);
    final key = normalized.toLowerCase();
    final alreadyExists = state.any((item) => item.path.toLowerCase() == key);
    if (alreadyExists) return;

    final name = p.basename(normalized);
    final ext = p.extension(normalized).toLowerCase().replaceFirst('.', '');
    final entry = LedgeTrayItem(
      path: normalized,
      name: name.isEmpty ? normalized : name,
      extension: ext,
      addedAt: DateTime.now(),
    );

    // Pinned items remain ordered before newly added unpinned items.
    final pinned = state.where((i) => i.pinned).toList(growable: false);
    final unpinned = state.where((i) => !i.pinned).toList(growable: false);
    state = List.unmodifiable([...pinned, entry, ...unpinned]);
  }

  /// Removes the tray entry matching [path].
  void remove(String path) {
    final key = p.normalize(path.trim()).toLowerCase();
    state = List.unmodifiable(
      state.where((item) => item.path.toLowerCase() != key),
    );
  }

  /// Toggles the pinned flag for the entry matching [path].
  void togglePin(String path) {
    final key = p.normalize(path.trim()).toLowerCase();
    final updated = [
      for (final item in state)
        if (item.path.toLowerCase() == key)
          item.copyWith(pinned: !item.pinned)
        else
          item,
    ];
    final pinned = updated.where((i) => i.pinned);
    final unpinned = updated.where((i) => !i.pinned);
    state = List.unmodifiable([...pinned, ...unpinned]);
  }

  /// Clears all unpinned entries while keeping pinned links intact.
  void clearUnpinned() {
    state = List.unmodifiable(state.where((item) => item.pinned));
  }
}

final ledgeTrayProvider =
    NotifierProvider<LedgeTrayNotifier, List<LedgeTrayItem>>(
  LedgeTrayNotifier.new,
);
