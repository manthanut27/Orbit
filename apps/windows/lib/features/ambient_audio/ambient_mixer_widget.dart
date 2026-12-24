import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../core/theme/orbit_tokens.dart';

class AmbientTrack {
  final String id;
  final String label;
  final double volume;
  final bool muted;

  const AmbientTrack({
    required this.id,
    required this.label,
    this.volume = 0.5,
    this.muted = false,
  });

  AmbientTrack copyWith({double? volume, bool? muted}) => AmbientTrack(
        id: id,
        label: label,
        volume: (volume ?? this.volume).clamp(0.0, 1.0),
        muted: muted ?? this.muted,
      );
}

class AmbientMixerState {
  final bool isPlaying;
  final String activePreset;
  final List<AmbientTrack> tracks;

  const AmbientMixerState({
    this.isPlaying = false,
    this.activePreset = 'Deep Focus',
    this.tracks = const [
      AmbientTrack(id: 'rain', label: 'Rain', volume: 0.45),
      AmbientTrack(id: 'static', label: 'Soft Static', volume: 0.25),
      AmbientTrack(id: 'lofi', label: 'Lo-Fi Room', volume: 0.35),
    ],
  });

  AmbientMixerState copyWith({
    bool? isPlaying,
    String? activePreset,
    List<AmbientTrack>? tracks,
  }) =>
      AmbientMixerState(
        isPlaying: isPlaying ?? this.isPlaying,
        activePreset: activePreset ?? this.activePreset,
        tracks: tracks ?? this.tracks,
      );
}

/// Strictly local-only ambient focus audio mixer state (zero external network calls).
class AmbientMixerNotifier extends Notifier<AmbientMixerState> {
  @override
  AmbientMixerState build() => const AmbientMixerState();

  void toggleMaster() {
    state = state.copyWith(isPlaying: !state.isPlaying);
  }

  void setTrackVolume(String id, double volume) {
    final clamped = volume.clamp(0.0, 1.0);
    state = state.copyWith(
      tracks: [
        for (final t in state.tracks)
          if (t.id == id) t.copyWith(volume: clamped) else t,
      ],
    );
  }

  void toggleTrackMute(String id) {
    state = state.copyWith(
      tracks: [
        for (final t in state.tracks)
          if (t.id == id) t.copyWith(muted: !t.muted) else t,
      ],
    );
  }

  void applyPreset(String presetName) {
    final nextTracks = switch (presetName) {
      'Rainy Cafe' => const [
          AmbientTrack(id: 'rain', label: 'Rain', volume: 0.70),
          AmbientTrack(id: 'static', label: 'Soft Static', volume: 0.15),
          AmbientTrack(id: 'lofi', label: 'Lo-Fi Room', volume: 0.55),
        ],
      'Silent' => const [
          AmbientTrack(id: 'rain', label: 'Rain', volume: 0.0, muted: true),
          AmbientTrack(id: 'static', label: 'Soft Static', volume: 0.0, muted: true),
          AmbientTrack(id: 'lofi', label: 'Lo-Fi Room', volume: 0.0, muted: true),
        ],
      _ => const [
          AmbientTrack(id: 'rain', label: 'Rain', volume: 0.45),
          AmbientTrack(id: 'static', label: 'Soft Static', volume: 0.25),
          AmbientTrack(id: 'lofi', label: 'Lo-Fi Room', volume: 0.35),
        ],
    };
    state = state.copyWith(
      activePreset: presetName,
      tracks: nextTracks,
      isPlaying: presetName == 'Silent' ? false : state.isPlaying,
    );
  }
}

final ambientMixerProvider =
    NotifierProvider<AmbientMixerNotifier, AmbientMixerState>(
  AmbientMixerNotifier.new,
);

/// Pure policy helper governing idle/break posture & hydration nudges.
class IdleNudgePolicy {
  /// Always returns `false` during third-party fullscreen apps/games.
  static bool shouldShowNudge({
    required bool isThirdPartyFullscreen,
    required int idleSeconds,
    required int activeMinutes,
    int thresholdMinutes = 50,
    bool snoozed = false,
    bool dismissed = false,
  }) {
    if (isThirdPartyFullscreen) return false;
    if (snoozed || dismissed) return false;
    if (idleSeconds >= 300) return false;
    return activeMinutes >= thresholdMinutes;
  }
}

class AmbientMixerWidget extends ConsumerWidget {
  const AmbientMixerWidget({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mixer = ref.watch(ambientMixerProvider);
    final notifier = ref.read(ambientMixerProvider.notifier);

    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Local Ambient Mixer',
                  style: OrbitTokens.typeH3,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: OrbitTokens.accentSubtle,
                  borderRadius: BorderRadius.circular(OrbitTokens.radiusXs),
                ),
                child: const Text('Local-only', style: OrbitTokens.typeMicro),
              ),
              const SizedBox(width: 6),
              IconButton.filled(
                key: const ValueKey('ambient-master-toggle'),
                tooltip: mixer.isPlaying ? 'Pause all' : 'Play all',
                icon: Icon(mixer.isPlaying ? Icons.pause : Icons.play_arrow, size: 16),
                onPressed: notifier.toggleMaster,
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            children: [
              for (final preset in const ['Deep Focus', 'Rainy Cafe', 'Silent'])
                ChoiceChip(
                  label: Text(preset, style: const TextStyle(fontSize: 10)),
                  selected: mixer.activePreset == preset,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => notifier.applyPreset(preset),
                ),
            ],
          ),
          const SizedBox(height: 8),
          for (final track in mixer.tracks)
            Row(
              children: [
                IconButton(
                  key: ValueKey('ambient-mute-${track.id}'),
                  tooltip: track.muted ? 'Unmute ${track.label}' : 'Mute ${track.label}',
                  icon: Icon(
                    track.muted ? Icons.volume_off : Icons.volume_up,
                    size: 15,
                    color: track.muted ? OrbitTokens.textMuted : OrbitTokens.accentPrimary,
                  ),
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                  padding: EdgeInsets.zero,
                  onPressed: () => notifier.toggleTrackMute(track.id),
                ),
                SizedBox(
                  width: 72,
                  child: Text(
                    track.label,
                    style: const TextStyle(fontSize: 11),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                Expanded(
                  child: Slider(
                    key: ValueKey('ambient-slider-${track.id}'),
                    value: track.muted ? 0.0 : track.volume,
                    onChanged: (v) => notifier.setTrackVolume(track.id, v),
                  ),
                ),
                SizedBox(
                  width: 34,
                  child: Text(
                    '${((track.muted ? 0.0 : track.volume) * 100).round()}%',
                    textAlign: TextAlign.right,
                    style: OrbitTokens.tabularStyle(
                      fontSize: 10,
                      color: OrbitTokens.textSecondary,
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
