import 'package:material_ui/material_ui.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_glass.dart';
import '../../core/theme/orbit_tokens.dart';

/// Draggable, resizable Obsidian Glass widget card with:
/// - `OrbitGlassSurface` adaptive blur (AC / battery / low-battery / high-contrast)
/// - `RepaintBoundary` per card so sibling widgets never repaint unnecessarily
/// - Magnetic `8px` grid snapping (`snapToGrid`)
/// - Light drag lift (`scale ~1.02`, upgraded border alpha, soft shadow bloom)
/// - Crisp settle animation with `0ms` reduced-motion fallback
/// - Clamped min/max resize bounds
class DraggableResizableWidgetFrame extends StatefulWidget {
  final WidgetPlacement placement;
  final String title;
  final IconData icon;
  final Widget child;
  final ValueChanged<Offset> onMove;
  final ValueChanged<Size> onResize;
  final VoidCallback onHide;
  final double minWidth;
  final double minHeight;
  final double maxWidth;
  final double maxHeight;
  final double snapGridSize;
  final bool onBattery;
  final bool lowBattery;
  final bool highContrast;
  final bool reducedMotion;

  const DraggableResizableWidgetFrame({
    super.key,
    required this.placement,
    required this.title,
    required this.icon,
    required this.child,
    required this.onMove,
    required this.onResize,
    required this.onHide,
    this.minWidth = 240.0,
    this.minHeight = 180.0,
    this.maxWidth = 900.0,
    this.maxHeight = 650.0,
    this.snapGridSize = OrbitTokens.gridStep,
    this.onBattery = false,
    this.lowBattery = false,
    this.highContrast = false,
    this.reducedMotion = false,
  });

  /// Snaps a coordinate/dimension to the nearest magnetic grid step (default 8px).
  static double snapToGrid(double value, {double gridSize = OrbitTokens.gridStep}) {
    if (gridSize <= 0) return value;
    return (value / gridSize).roundToDouble() * gridSize;
  }

  /// Clamps a widget size to configured min/max bounds and snaps to [gridSize].
  static Size clampSize(
    Size size, {
    double minWidth = 240.0,
    double minHeight = 180.0,
    double maxWidth = 900.0,
    double maxHeight = 650.0,
    double gridSize = OrbitTokens.gridStep,
  }) {
    final snappedW = snapToGrid(size.width, gridSize: gridSize).clamp(minWidth, maxWidth);
    final snappedH = snapToGrid(size.height, gridSize: gridSize).clamp(minHeight, maxHeight);
    return Size(snappedW, snappedH);
  }

  @override
  State<DraggableResizableWidgetFrame> createState() =>
      _DraggableResizableWidgetFrameState();
}

class _DraggableResizableWidgetFrameState
    extends State<DraggableResizableWidgetFrame> {
  bool _isDragging = false;
  Offset _pendingDragDelta = Offset.zero;
  Size? _pendingResize;

  void _handleDragStart(DragStartDetails _) {
    setState(() {
      _isDragging = true;
      _pendingDragDelta = Offset.zero;
    });
  }

  void _handleDragUpdate(DragUpdateDetails details) {
    _pendingDragDelta += details.delta;
    final snappedDx = DraggableResizableWidgetFrame.snapToGrid(
      _pendingDragDelta.dx,
      gridSize: widget.snapGridSize,
    );
    final snappedDy = DraggableResizableWidgetFrame.snapToGrid(
      _pendingDragDelta.dy,
      gridSize: widget.snapGridSize,
    );
    if (snappedDx != 0 || snappedDy != 0) {
      _pendingDragDelta -= Offset(snappedDx, snappedDy);
      widget.onMove(Offset(snappedDx, snappedDy));
    }
  }

  void _handleDragEnd() {
    setState(() {
      _isDragging = false;
      _pendingDragDelta = Offset.zero;
    });
  }

  void _handleResizeStart(DragStartDetails _) {
    _pendingResize = Size(widget.placement.width, widget.placement.height);
  }

  void _handleResizeUpdate(DragUpdateDetails details) {
    final base = _pendingResize ?? Size(widget.placement.width, widget.placement.height);
    final rawNext = Size(base.width + details.delta.dx, base.height + details.delta.dy);
    _pendingResize = rawNext;
    final clamped = DraggableResizableWidgetFrame.clampSize(
      rawNext,
      minWidth: widget.minWidth,
      minHeight: widget.minHeight,
      maxWidth: widget.maxWidth,
      maxHeight: widget.maxHeight,
      gridSize: widget.snapGridSize,
    );
    widget.onResize(clamped);
  }

  void _handleResizeEnd() {
    _pendingResize = null;
  }

  @override
  Widget build(BuildContext context) {
    final sysReduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    final effectiveReduced = widget.reducedMotion || sysReduced;
    final liftDuration = OrbitTokens.effectiveDuration(
      _isDragging ? OrbitTokens.motionDragLift : OrbitTokens.motionSpatial,
      reducedMotion: effectiveReduced,
    );

    final borderColor = _isDragging
        ? OrbitTokens.borderStrong
        : OrbitTokens.borderHairline;

    final shadows = <BoxShadow>[
      BoxShadow(
        color: Colors.black.withValues(alpha: _isDragging ? 0.56 : 0.42),
        blurRadius: _isDragging ? 26 : 16,
        offset: Offset(0, _isDragging ? 10 : 6),
      ),
      if (_isDragging)
        BoxShadow(
          color: OrbitTokens.accentPrimary.withValues(alpha: 0.14),
          blurRadius: 24,
          spreadRadius: 1,
        ),
    ];

    return Positioned(
      left: widget.placement.x,
      top: widget.placement.y,
      width: widget.placement.width,
      height: widget.placement.height,
      child: RepaintBoundary(
        child: AnimatedScale(
          scale: _isDragging && !effectiveReduced ? OrbitTokens.dragLiftScale : 1.0,
          duration: liftDuration,
          curve: _isDragging ? OrbitTokens.curveStandard : OrbitTokens.curveSpatial,
          child: OrbitGlassSurface(
            borderRadius: OrbitTokens.radiusMd,
            blurSigma: OrbitTokens.blurCard,
            borderColor: borderColor,
            boxShadow: shadows,
            onBattery: widget.onBattery,
            lowBattery: widget.lowBattery,
            highContrast: widget.highContrast,
            child: Column(
              children: [
                GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onPanStart: _handleDragStart,
                  onPanUpdate: _handleDragUpdate,
                  onPanEnd: (_) => _handleDragEnd(),
                  onPanCancel: _handleDragEnd,
                  child: MouseRegion(
                    cursor: SystemMouseCursors.move,
                    child: Container(
                      height: 36,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      decoration: BoxDecoration(
                        color: OrbitTokens.bgElevated.withValues(alpha: 0.42),
                        border: const Border(
                          bottom: BorderSide(color: OrbitTokens.borderHairline),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 6,
                            height: 6,
                            decoration: const BoxDecoration(
                              color: OrbitTokens.accentPrimary,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(widget.icon, size: 14, color: OrbitTokens.accentPrimary),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              widget.title.toUpperCase(),
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                                color: OrbitTokens.textPrimary,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Hide widget',
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                            icon: const Icon(
                              Icons.visibility_off_outlined,
                              size: 14,
                              color: OrbitTokens.textSecondary,
                            ),
                            onPressed: widget.onHide,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.all(OrbitTokens.spaceMd),
                    child: widget.child,
                  ),
                ),
                Align(
                  alignment: Alignment.bottomRight,
                  child: GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onPanStart: _handleResizeStart,
                    onPanUpdate: _handleResizeUpdate,
                    onPanEnd: (_) => _handleResizeEnd(),
                    onPanCancel: _handleResizeEnd,
                    child: const MouseRegion(
                      cursor: SystemMouseCursors.resizeDownRight,
                      child: Padding(
                        padding: EdgeInsets.all(4),
                        child: Icon(
                          Icons.south_east,
                          size: 12,
                          color: OrbitTokens.textMuted,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
