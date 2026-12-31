import 'package:material_ui/material_ui.dart';

/// Descriptor for a single tile in the Orbit Island 5×2 Launcher Grid.
class LedgeLauncherTile {
  final String id;
  final String label;
  final IconData icon;
  final Color tint;
  final bool isActive;
  final Color? activeDotColor;
  final VoidCallback? onTap;

  const LedgeLauncherTile({
    required this.id,
    required this.label,
    required this.icon,
    required this.tint,
    this.isActive = false,
    this.activeDotColor,
    this.onTap,
  });
}

/// Orbit Island 5×2 Launcher Grid with vertical page snapping and dot pager.
///
/// Mirrors the `DESIGN.md` grid spec: five tiles per row, two rows per page,
/// clean dark rounded tiles, and an active green/orange status dot.
class LedgeLauncherGrid extends StatefulWidget {
  static const int columns = 5;
  static const int rowsPerPage = 2;
  static const int tilesPerPage = columns * rowsPerPage;

  final List<LedgeLauncherTile> tiles;
  final double height;
  final EdgeInsetsGeometry padding;

  const LedgeLauncherGrid({
    super.key,
    required this.tiles,
    this.height = 170,
    this.padding = const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
  });

  @override
  State<LedgeLauncherGrid> createState() => _LedgeLauncherGridState();
}

class _LedgeLauncherGridState extends State<LedgeLauncherGrid> {
  final PageController _pageController = PageController();
  int _currentPage = 0;

  @override
  void dispose() {
    _pageController.dispose();
    super.dispose();
  }

  int get _pageCount => widget.tiles.isEmpty
      ? 1
      : (widget.tiles.length / LedgeLauncherGrid.tilesPerPage).ceil();

  void _jumpToPage(int index) {
    if (!_pageController.hasClients) return;
    _pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
    );
  }

  @override
  Widget build(BuildContext context) {
    final pageCount = _pageCount;

    return SizedBox(
      height: widget.height,
      child: Padding(
        padding: widget.padding,
        child: widget.tiles.isEmpty
            ? Center(
                child: Text(
                  'No launcher actions configured',
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.white.withValues(alpha: 0.55),
                  ),
                ),
              )
            : Row(
                children: [
                  Expanded(
                    child: PageView.builder(
                      controller: _pageController,
                      scrollDirection: Axis.vertical,
                      itemCount: pageCount,
                      onPageChanged: (page) {
                        if (_currentPage != page) {
                          setState(() => _currentPage = page);
                        }
                      },
                      itemBuilder: (context, pageIndex) {
                        final start =
                            pageIndex * LedgeLauncherGrid.tilesPerPage;
                        final end = (start + LedgeLauncherGrid.tilesPerPage)
                            .clamp(0, widget.tiles.length);
                        final pageTiles = widget.tiles.sublist(start, end);

                        return _LauncherGridPage(tiles: pageTiles);
                      },
                    ),
                  ),
                  if (pageCount > 1) ...[
                    const SizedBox(width: 8),
                    Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: List.generate(pageCount, (index) {
                        final selected = index == _currentPage;
                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: InkWell(
                            onTap: () => _jumpToPage(index),
                            borderRadius: BorderRadius.circular(999),
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.white.withValues(
                                  alpha: selected ? 0.90 : 0.30,
                                ),
                              ),
                            ),
                          ),
                        );
                      }),
                    ),
                  ],
                ],
              ),
      ),
    );
  }
}

class _LauncherGridPage extends StatelessWidget {
  final List<LedgeLauncherTile> tiles;

  const _LauncherGridPage({required this.tiles});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (var row = 0; row < LedgeLauncherGrid.rowsPerPage; row++) ...[
          if (row > 0) const SizedBox(height: 8),
          Expanded(
            child: Row(
              children: [
                for (var col = 0; col < LedgeLauncherGrid.columns; col++) ...[
                  if (col > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _buildSlot(row * LedgeLauncherGrid.columns + col),
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSlot(int index) {
    if (index >= tiles.length) {
      return const SizedBox.shrink();
    }
    return _LauncherTileCard(tile: tiles[index]);
  }
}

class _LauncherTileCard extends StatefulWidget {
  final LedgeLauncherTile tile;

  const _LauncherTileCard({required this.tile});

  @override
  State<_LauncherTileCard> createState() => _LauncherTileCardState();
}

class _LauncherTileCardState extends State<_LauncherTileCard> {
  static const Color _kGreen = Color(0xFF30D158);
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final tile = widget.tile;
    final dotColor = tile.activeDotColor ?? _kGreen;
    final baseFill = widget.tile.isActive
        ? tile.tint.withValues(alpha: _hovered ? 0.24 : 0.16)
        : Colors.white.withValues(alpha: _hovered ? 0.14 : 0.08);
    final borderColor = widget.tile.isActive
        ? tile.tint.withValues(alpha: 0.45)
        : Colors.white.withValues(alpha: _hovered ? 0.18 : 0.10);

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: Semantics(
        button: tile.onTap != null,
        label: tile.isActive ? '${tile.label}, active' : tile.label,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: tile.onTap,
            borderRadius: BorderRadius.circular(14),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 120),
              curve: Curves.easeOutCubic,
              decoration: BoxDecoration(
                color: baseFill,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: borderColor, width: 1),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
              child: Stack(
                children: [
                  if (tile.isActive)
                    Positioned(
                      top: 2,
                      right: 2,
                      child: Container(
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: dotColor,
                          boxShadow: [
                            BoxShadow(
                              color: dotColor.withValues(alpha: 0.6),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                      ),
                    ),
                  Center(
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: tile.tint.withValues(
                              alpha: tile.isActive ? 0.28 : 0.18,
                            ),
                            borderRadius: BorderRadius.circular(9),
                          ),
                          child: Icon(
                            tile.icon,
                            size: 16,
                            color: tile.tint,
                          ),
                        ),
                        const SizedBox(height: 5),
                        Text(
                          tile.label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: Colors.white,
                            height: 1.15,
                          ),
                        ),
                      ],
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
