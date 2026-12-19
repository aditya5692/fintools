import 'package:flutter/material.dart';

/// Responsive multi-column grid that automatically adapts column counts
/// as the browser window resizes — preventing RenderFlex horizontal overflows.
class ResponsiveGrid extends StatelessWidget {
  final List<Widget> children;
  final int desktopCols;
  final int tabletCols;
  final int mobileCols;
  final double spacing;
  final double runSpacing;
  final double? minItemWidth;
  final double desktopBreakpoint;
  final double tabletBreakpoint;

  const ResponsiveGrid({
    super.key,
    required this.children,
    this.desktopCols = 4,
    this.tabletCols = 2,
    this.mobileCols = 1,
    this.spacing = 16,
    this.runSpacing = 16,
    this.minItemWidth,
    this.desktopBreakpoint = 960,
    this.tabletBreakpoint = 600,
  });

  @override
  Widget build(BuildContext context) {
    if (children.isEmpty) return const SizedBox.shrink();

    return LayoutBuilder(
      builder: (context, constraints) {
        final maxW = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;

        int cols;
        if (minItemWidth != null) {
          cols = ((maxW + spacing) / (minItemWidth! + spacing)).floor();
        } else if (maxW >= desktopBreakpoint) {
          cols = desktopCols;
        } else if (maxW >= tabletBreakpoint) {
          cols = tabletCols;
        } else {
          cols = mobileCols;
        }
        cols = cols.clamp(1, children.length);

        final itemWidth = ((maxW - spacing * (cols - 1)) / cols).clamp(
          120.0,
          double.infinity,
        );

        return Wrap(
          spacing: spacing,
          runSpacing: runSpacing,
          children: children
              .map((child) => SizedBox(width: itemWidth, child: child))
              .toList(),
        );
      },
    );
  }
}

/// Wraps any DataTable so it stretches to full width on large monitors
/// and scrolls horizontally smoothly on narrow/resized windows with zero overflow.
class ScrollableDataTable extends StatelessWidget {
  final Widget child;

  const ScrollableDataTable({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minWidth: constraints.maxWidth.isFinite
                  ? constraints.maxWidth
                  : 0,
            ),
            child: child,
          ),
        );
      },
    );
  }
}

/// Returns adaptive outer page padding for desktop / tablet / mobile viewports.
EdgeInsets responsivePagePadding(BuildContext context) {
  final w = MediaQuery.sizeOf(context).width;
  if (w >= 1024) return const EdgeInsets.all(28);
  if (w >= 640) return const EdgeInsets.all(20);
  return const EdgeInsets.all(14);
}
