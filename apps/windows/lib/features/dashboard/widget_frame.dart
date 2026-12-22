import 'dart:ui';
import 'package:flutter/material.dart';
import '../../app/orbit_providers.dart';
import '../../core/theme/orbit_tokens.dart';

class DraggableResizableWidgetFrame extends StatelessWidget {
  final WidgetPlacement placement;
  final String title;
  final IconData icon;
  final Widget child;
  final ValueChanged<Offset> onMove;
  final ValueChanged<Size> onResize;
  final VoidCallback onHide;

  const DraggableResizableWidgetFrame({
    super.key,
    required this.placement,
    required this.title,
    required this.icon,
    required this.child,
    required this.onMove,
    required this.onResize,
    required this.onHide,
  });

  @override
  Widget build(BuildContext context) {
    final opacity = Theme.of(context).scaffoldBackgroundColor.a;
    final cardAlpha = (opacity * 0.54).clamp(0.32, 0.78);

    return Positioned(
      left: placement.x,
      top: placement.y,
      width: placement.width,
      height: placement.height,
      child: Container(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(OrbitTokens.radiusMd),
          boxShadow: [
            BoxShadow(
              color: OrbitTokens.accentPrimary.withValues(alpha: 0.08),
              blurRadius: 20,
              spreadRadius: 1,
            ),
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.45),
              blurRadius: 16,
              offset: const Offset(0, 6),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(OrbitTokens.radiusMd),
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: OrbitTokens.bgCard.withValues(alpha: cardAlpha),
                borderRadius: BorderRadius.circular(OrbitTokens.radiusMd),
                border: Border.all(
                  color: OrbitTokens.accentPrimary.withValues(alpha: 0.24),
                  width: 1,
                ),
              ),
              child: Column(
                children: [
                  GestureDetector(
                    onPanUpdate: (details) => onMove(details.delta),
                    child: MouseRegion(
                      cursor: SystemMouseCursors.move,
                      child: Container(
                        height: 36,
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        decoration: BoxDecoration(
                          color: OrbitTokens.bgElevated.withValues(alpha: 0.48),
                          border: Border(
                            bottom: BorderSide(
                              color: OrbitTokens.accentPrimary.withValues(alpha: 0.18),
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                color: OrbitTokens.accentPrimary,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: OrbitTokens.accentPrimary.withValues(alpha: 0.6),
                                    blurRadius: 6,
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
                            Icon(icon, size: 14, color: OrbitTokens.accentPrimary),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                title.toUpperCase(),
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
                              onPressed: onHide,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.all(10),
                      child: child,
                    ),
                  ),
                  Align(
                    alignment: Alignment.bottomRight,
                    child: GestureDetector(
                      onPanUpdate: (details) {
                        final nextW = (placement.width + details.delta.dx).clamp(240.0, 900.0);
                        final nextH = (placement.height + details.delta.dy).clamp(180.0, 650.0);
                        onResize(Size(nextW, nextH));
                      },
                      child: const MouseRegion(
                        cursor: SystemMouseCursors.resizeDownRight,
                        child: Padding(
                          padding: EdgeInsets.all(4),
                          child: Icon(Icons.south_east, size: 12, color: OrbitTokens.textMuted),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
