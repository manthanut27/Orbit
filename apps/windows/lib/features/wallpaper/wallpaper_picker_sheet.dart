import 'dart:ffi' as ffi;
import 'dart:io';
import 'package:ffi/ffi.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_tokens.dart';
import '../../platform/windows/windows_native_bridge.dart';
import 'wallpaper_controller.dart';

/// Opens the native Windows file picker (`comdlg32.dll` `GetOpenFileNameW`)
/// without adding any extra pub packages. Returns `null` if cancelled or unsupported.
Future<String?> pickWallpaperFileNative() async {
  if (!Platform.isWindows) return null;

  final comdlg = ffi.DynamicLibrary.open('comdlg32.dll');
  final getOpenFileName = comdlg.lookupFunction<
      ffi.Int32 Function(ffi.Pointer<_OpenFileNameW>),
      int Function(ffi.Pointer<_OpenFileNameW>)>('GetOpenFileNameW');

  const maxChars = 1024;
  const ofnFileMustExist = 0x00001000;
  const ofnPathMustExist = 0x00000800;
  const ofnNoChangeDir = 0x00000008;
  const ofnHideReadOnly = 0x00000004;

  final ofn = calloc<_OpenFileNameW>();
  final fileBuffer = calloc<ffi.Uint16>(maxChars);
  final titlePtr = 'Select Orbit Wallpaper'.toNativeUtf16();
  final filterUnits = _encodeDoubleNullFilter(const [
    'Wallpaper Media (*.png;*.jpg;*.jpeg;*.webp;*.mp4;*.webm)',
    '*.png;*.jpg;*.jpeg;*.webp;*.mp4;*.webm',
    'Images (*.png;*.jpg;*.jpeg;*.webp)',
    '*.png;*.jpg;*.jpeg;*.webp',
    'Videos (*.mp4;*.webm)',
    '*.mp4;*.webm',
    'All Files (*.*)',
    '*.*',
  ]);

  try {
    ofn.ref
      ..lStructSize = ffi.sizeOf<_OpenFileNameW>()
      ..hwndOwner = ffi.nullptr
      ..hInstance = ffi.nullptr
      ..lpstrFilter = filterUnits.cast<Utf16>()
      ..lpstrCustomFilter = ffi.nullptr
      ..nMaxCustFilter = 0
      ..nFilterIndex = 1
      ..lpstrFile = fileBuffer.cast<Utf16>()
      ..nMaxFile = maxChars
      ..lpstrFileTitle = ffi.nullptr
      ..nMaxFileTitle = 0
      ..lpstrInitialDir = ffi.nullptr
      ..lpstrTitle = titlePtr
      ..flags = ofnFileMustExist | ofnPathMustExist | ofnNoChangeDir | ofnHideReadOnly
      ..nFileOffset = 0
      ..nFileExtension = 0
      ..lpstrDefExt = ffi.nullptr
      ..lCustData = 0
      ..lpfnHook = ffi.nullptr
      ..lpTemplateName = ffi.nullptr
      ..pvReserved = ffi.nullptr
      ..dwReserved = 0
      ..flagsEx = 0;

    final ok = getOpenFileName(ofn);
    if (ok == 0) return null;
    final selected = fileBuffer.cast<Utf16>().toDartString().trim();
    return selected.isEmpty ? null : selected;
  } finally {
    calloc.free(filterUnits);
    calloc.free(titlePtr);
    calloc.free(fileBuffer);
    calloc.free(ofn);
  }
}

ffi.Pointer<ffi.Uint16> _encodeDoubleNullFilter(List<String> pairs) {
  final units = <int>[];
  for (final s in pairs) {
    units.addAll(s.codeUnits);
    units.add(0);
  }
  units.add(0);
  final ptr = calloc<ffi.Uint16>(units.length);
  for (var i = 0; i < units.length; i++) {
    ptr[i] = units[i];
  }
  return ptr;
}

final class _OpenFileNameW extends ffi.Struct {
  @ffi.Uint32()
  external int lStructSize;
  external ffi.Pointer<ffi.Void> hwndOwner;
  external ffi.Pointer<ffi.Void> hInstance;
  external ffi.Pointer<Utf16> lpstrFilter;
  external ffi.Pointer<Utf16> lpstrCustomFilter;
  @ffi.Uint32()
  external int nMaxCustFilter;
  @ffi.Uint32()
  external int nFilterIndex;
  external ffi.Pointer<Utf16> lpstrFile;
  @ffi.Uint32()
  external int nMaxFile;
  external ffi.Pointer<Utf16> lpstrFileTitle;
  @ffi.Uint32()
  external int nMaxFileTitle;
  external ffi.Pointer<Utf16> lpstrInitialDir;
  external ffi.Pointer<Utf16> lpstrTitle;
  @ffi.Uint32()
  external int flags;
  @ffi.Uint16()
  external int nFileOffset;
  @ffi.Uint16()
  external int nFileExtension;
  external ffi.Pointer<Utf16> lpstrDefExt;
  @ffi.IntPtr()
  external int lCustData;
  external ffi.Pointer<ffi.Void> lpfnHook;
  external ffi.Pointer<Utf16> lpTemplateName;
  external ffi.Pointer<ffi.Void> pvReserved;
  @ffi.Uint32()
  external int dwReserved;
  @ffi.Uint32()
  external int flagsEx;
}

/// Obsidian Glass picker dialog/sheet for selecting, validating, persisting,
/// and clearing local wallpapers for Orbit Full-Screen Mode.
class WallpaperPickerSheet extends ConsumerStatefulWidget {
  final Future<String?> Function()? filePicker;

  const WallpaperPickerSheet({
    super.key,
    this.filePicker,
  });

  @override
  ConsumerState<WallpaperPickerSheet> createState() => _WallpaperPickerSheetState();
}

class _WallpaperPickerSheetState extends ConsumerState<WallpaperPickerSheet> {
  late final TextEditingController _pathCtrl;
  bool _busy = false;
  String? _statusNote;

  @override
  void initState() {
    super.initState();
    final current = ref.read(wallpaperControllerProvider).selectedPath ?? '';
    _pathCtrl = TextEditingController(text: current);
  }

  @override
  void dispose() {
    _pathCtrl.dispose();
    super.dispose();
  }

  PowerStatus get _currentPower =>
      ref.read(powerStatusProvider).value ?? const PowerStatus.unavailable();

  Future<void> _browseFile() async {
    setState(() {
      _busy = true;
      _statusNote = null;
    });
    try {
      final picker = widget.filePicker ?? pickWallpaperFileNative;
      final path = await picker();
      if (!mounted || path == null) return;
      _pathCtrl.text = path;
      await _applyPath(path);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _applyPath(String rawPath) async {
    setState(() {
      _busy = true;
      _statusNote = null;
    });
    try {
      final result = await ref
          .read(wallpaperControllerProvider.notifier)
          .selectMediaFile(rawPath, power: _currentPower);
      if (!mounted) return;
      if (result.isValid) {
        setState(() {
          _statusNote = result.isVideo
              ? WallpaperController.videoPlaybackUnavailableNotice
              : 'Image wallpaper applied & saved.';
        });
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _clear() {
    ref.read(wallpaperControllerProvider.notifier).clearToStatic();
    _pathCtrl.clear();
    setState(() => _statusNote = 'Reset to static obsidian backdrop.');
  }

  @override
  Widget build(BuildContext context) {
    final wp = ref.watch(wallpaperControllerProvider);
    final power = ref.watch(powerStatusProvider).value ?? const PowerStatus.unavailable();

    final powerSummary = switch (wp.playbackState) {
      WallpaperPlaybackState.liveAc => ('Active on AC power', OrbitStatusTone.done),
      WallpaperPlaybackState.pausedOnBattery => ('Auto-paused on battery', OrbitStatusTone.paused),
      WallpaperPlaybackState.pausedLowBattery => ('Auto-paused — low battery', OrbitStatusTone.paused),
      WallpaperPlaybackState.pausedManual => ('Manually paused', OrbitStatusTone.paused),
      WallpaperPlaybackState.mediaError => ('Validation failed', OrbitStatusTone.error),
      WallpaperPlaybackState.staticFallback => wp.hasImageWallpaper
          ? ('Static image active', OrbitStatusTone.done)
          : wp.hasVideoWallpaper
              ? ('Power unknown — static fallback', OrbitStatusTone.unknown)
              : ('Static Obsidian', OrbitStatusTone.idle),
    };

    return Material(
      color: OrbitTokens.bgCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(OrbitTokens.radiusLg),
        side: const BorderSide(color: OrbitTokens.borderHairline),
      ),
      child: Container(
        constraints: const BoxConstraints(maxWidth: 520),
        padding: const EdgeInsets.all(OrbitTokens.spaceLg),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
          Row(
            children: [
              const Icon(Icons.wallpaper_outlined, size: 18, color: OrbitTokens.accentPrimary),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Full-Screen Wallpaper', style: OrbitTokens.typeH3),
              ),
              IconButton(
                tooltip: 'Close',
                icon: const Icon(Icons.close, size: 18),
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                onPressed: () => Navigator.of(context).pop(),
              ),
            ],
          ),
          const SizedBox(height: 6),
          const Text(
            'Choose a local image (.png, .jpg, .webp) or video (.mp4, .webm, max 50 MiB). '
            'Files are validated locally with magic bytes before applying.',
            style: TextStyle(fontSize: 12, color: OrbitTokens.textSecondary),
          ),
          const SizedBox(height: 12),

          // Current status badge
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: powerSummary.$2.color.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(OrbitTokens.radiusPill),
              border: Border.all(color: powerSummary.$2.color.withValues(alpha: 0.36)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(powerSummary.$2.icon, size: 13, color: powerSummary.$2.color),
                const SizedBox(width: 6),
                Text(
                  powerSummary.$1,
                  style: const TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                    color: OrbitTokens.textPrimary,
                  ),
                ),
              ],
            ),
          ),

          if (wp.hasVideoWallpaper) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: OrbitTokens.statusPaused.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                border: Border.all(color: OrbitTokens.statusPaused.withValues(alpha: 0.35)),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.info_outline, size: 15, color: OrbitTokens.statusPaused),
                  SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      WallpaperController.videoPlaybackUnavailableNotice,
                      style: TextStyle(fontSize: 11.5, color: OrbitTokens.textPrimary),
                    ),
                  ),
                ],
              ),
            ),
          ],

          if (wp.errorMessage != null) ...[
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: OrbitTokens.statusError.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(OrbitTokens.radiusSm),
                border: Border.all(color: OrbitTokens.statusError.withValues(alpha: 0.38)),
              ),
              child: Text(
                wp.errorMessage!,
                style: const TextStyle(fontSize: 11.5, color: OrbitTokens.statusError),
              ),
            ),
          ],

          if (_statusNote != null && wp.errorMessage == null && !wp.hasVideoWallpaper) ...[
            const SizedBox(height: 10),
            Text(
              _statusNote!,
              style: const TextStyle(fontSize: 11.5, color: OrbitTokens.statusDone),
            ),
          ],

          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              FilledButton.icon(
                key: const ValueKey('wallpaper-browse-button'),
                onPressed: _busy ? null : _browseFile,
                icon: const Icon(Icons.folder_open_outlined, size: 16),
                label: const Text('Browse Local File…'),
              ),
              OutlinedButton.icon(
                key: const ValueKey('wallpaper-clear-button'),
                onPressed: _busy ? null : _clear,
                icon: const Icon(Icons.layers_clear_outlined, size: 16),
                label: const Text('Clear / Static Obsidian'),
              ),
            ],
          ),

          const SizedBox(height: 12),
          const Text('OR PASTE LOCAL PATH', style: OrbitTokens.typeMicro),
          const SizedBox(height: 6),
          Row(
            children: [
              Expanded(
                child: TextField(
                  key: const ValueKey('wallpaper-path-input'),
                  controller: _pathCtrl,
                  style: const TextStyle(fontSize: 12.5, color: OrbitTokens.textPrimary),
                  decoration: InputDecoration(
                    hintText: r'C:\Users\...\wallpaper.png',
                    hintStyle: const TextStyle(fontSize: 12, color: OrbitTokens.textMuted),
                    isDense: true,
                    filled: true,
                    fillColor: OrbitTokens.bgScrim,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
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
                  onSubmitted: (v) => _applyPath(v),
                ),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const ValueKey('wallpaper-apply-button'),
                onPressed: _busy ? null : () => _applyPath(_pathCtrl.text),
                child: const Text('Apply'),
              ),
            ],
          ),

          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            dense: true,
            title: const Text(
              'Auto-pause video on battery power',
              style: TextStyle(fontSize: 12.5, color: OrbitTokens.textPrimary),
            ),
            subtitle: const Text(
              'Preserves laptop battery; automatically resumes on AC power.',
              style: TextStyle(fontSize: 11, color: OrbitTokens.textSecondary),
            ),
            value: wp.pauseOnBattery,
            onChanged: (v) => ref
                .read(wallpaperControllerProvider.notifier)
                .setPauseOnBattery(v, power: power),
          ),
        ],
      ),
        ),
      ),
    );
  }
}
