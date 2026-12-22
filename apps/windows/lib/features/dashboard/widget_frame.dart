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
    return Positioned(
      left: placement.x,
      top: placement.y,
      width: placement.width,
      height: placement.height,
      child: Card(
        margin: EdgeInsets.zero,
        child: Column(
          children: [
            // Dedicated drag handle header so inner controls don't trigger drags
            GestureDetector(
              onPanUpdate: (details) => onMove(details.delta),
              child: MouseRegion(
                cursor: SystemMouseCursors.move,
                child: Container(
                  height: 36,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: const BoxDecoration(
                    color: OrbitTokens.bgElevated,
                    borderRadius: BorderRadius.vertical(top: Radius.circular(OrbitTokens.radiusMd)),
                    border: Border(bottom: BorderSide(color: OrbitTokens.borderSubtle)),
                  ),
                  child: Row(
                    children: [
                      Icon(icon, size: 15, color: OrbitTokens.accentPrimary),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Hide widget',
                        padding: EdgeInsets.zero,
                        constraints: const BoxConstraints(minWidth: 24, minHeight: 24),
                        icon: const Icon(Icons.visibility_off_outlined, size: 14),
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
            // Bottom-right resize handle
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
                    child: Icon(Icons.drag_handle, size: 14, color: OrbitTokens.textMuted),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
