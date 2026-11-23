import 'package:flutter/material.dart';

import '../theme.dart';

/// Shimmer for skeleton placeholders. One animation drives every [Skeleton] below it,
/// so a whole loading screen shimmers in sync with a single ticker.
class Shimmer extends StatefulWidget {
  final Widget child;
  const Shimmer({super.key, required this.child});

  static ShimmerState? of(BuildContext context) => context.findAncestorStateOfType<ShimmerState>();

  @override
  State<Shimmer> createState() => ShimmerState();
}

class ShimmerState extends State<Shimmer> with SingleTickerProviderStateMixin {
  late final AnimationController ctrl =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1300))..repeat();

  @override
  void dispose() {
    ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Grey rounded placeholder that shimmers while content loads.
class Skeleton extends StatelessWidget {
  final double? width;
  final double height;
  final double radius;
  final bool circle;
  const Skeleton({super.key, this.width, this.height = 14, this.radius = 8, this.circle = false});

  @override
  Widget build(BuildContext context) {
    final shimmer = Shimmer.of(context);
    final box = Container(
      width: circle ? height : width,
      height: height,
      decoration: BoxDecoration(
        color: SD.surfaceHigh,
        shape: circle ? BoxShape.circle : BoxShape.rectangle,
        borderRadius: circle ? null : BorderRadius.circular(radius),
      ),
    );
    if (shimmer == null) return box;
    return AnimatedBuilder(
      animation: shimmer.ctrl,
      builder: (_, child) {
        final t = shimmer.ctrl.value;
        return ShaderMask(
          blendMode: BlendMode.srcATop,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment(-1.0 + 3 * t - 1, 0),
            end: Alignment(1.0 + 3 * t - 1, 0),
            colors: const [SD.surfaceHigh, Color(0xFF34343C), SD.surfaceHigh],
            stops: const [0.25, 0.5, 0.75],
          ).createShader(rect),
          child: child,
        );
      },
      child: box,
    );
  }
}

/// Skeleton of the live Dashboard (gauge card + value tiles), shown while connecting.
class DashboardSkeleton extends StatelessWidget {
  const DashboardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    Widget card(Widget child) => Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(SD.radius)),
          child: child,
        );
    return Shimmer(
      child: Column(children: [
        card(Row(children: const [
          Skeleton(height: 24, circle: true),
          SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Skeleton(width: 120, height: 14),
            SizedBox(height: 8),
            Skeleton(width: 180, height: 10),
          ])),
        ])),
        const SizedBox(height: 14),
        card(const Column(children: [
          Row(children: [Skeleton(width: 90, height: 12), Spacer(), Skeleton(width: 70, height: 20, radius: 8)]),
          SizedBox(height: 18),
          Skeleton(height: 200, circle: true),
          SizedBox(height: 18),
          Skeleton(width: 140, height: 36, radius: 18),
        ])),
        const SizedBox(height: 14),
        Row(children: [
          Expanded(child: card(const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Skeleton(width: 50, height: 10), SizedBox(height: 10), Skeleton(width: 90, height: 30), SizedBox(height: 10), Skeleton(height: 8),
          ]))),
          const SizedBox(width: 12),
          Expanded(child: card(const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Skeleton(width: 70, height: 10), SizedBox(height: 10), Skeleton(width: 80, height: 30), SizedBox(height: 10), Skeleton(height: 8),
          ]))),
        ]),
      ]),
    );
  }
}

/// List skeleton (device list, logs list).
class ListSkeleton extends StatelessWidget {
  final int rows;
  const ListSkeleton({super.key, this.rows = 3});

  @override
  Widget build(BuildContext context) {
    return Shimmer(
      child: Column(children: [
        for (var i = 0; i < rows; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(14)),
            child: const Row(children: [
              Skeleton(height: 32, circle: true),
              SizedBox(width: 14),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Skeleton(width: 140, height: 13),
                SizedBox(height: 8),
                Skeleton(width: 100, height: 10),
              ])),
            ]),
          ),
      ]),
    );
  }
}
