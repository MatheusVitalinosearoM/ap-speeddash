import 'package:flutter/material.dart';

import '../models/channels.dart';
import '../services/dash_layout.dart';
import '../services/dash_link.dart';
import '../theme.dart';

/// Lays the visible dashboard items out in rows: small = 1/3, medium = 1/2, large = full width.
class ChannelGrid extends StatelessWidget {
  final EngineData engine;
  final DashConfig config;
  final List<DashItem> items;
  final bool hideEmpty;
  const ChannelGrid({
    super.key,
    required this.engine,
    required this.config,
    required this.items,
    required this.hideEmpty,
  });

  @override
  Widget build(BuildContext context) {
    final shown = [
      for (final i in items)
        if (i.visible && channelById[i.id] != null && (!hideEmpty || channelById[i.id]!.read(engine) != null)) i,
    ];
    if (shown.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(builder: (context, box) {
      const gap = 10.0;
      double width(TileSize s) => switch (s) {
            TileSize.small => (box.maxWidth - 2 * gap) / 3,
            TileSize.medium => (box.maxWidth - gap) / 2,
            TileSize.large => box.maxWidth,
          };
      return Wrap(spacing: gap, runSpacing: gap, children: [
        for (final i in shown)
          SizedBox(
            width: width(i.size),
            child: ChannelTile(channel: channelById[i.id]!, size: i.size, engine: engine, config: config),
          ),
      ]);
    });
  }
}

class ChannelTile extends StatelessWidget {
  final Channel channel;
  final TileSize size;
  final EngineData engine;
  final DashConfig config;
  const ChannelTile({super.key, required this.channel, required this.size, required this.engine, required this.config});

  @override
  Widget build(BuildContext context) {
    final v = channel.read(engine);
    final alert = v == null ? null : channel.alert?.call(v, engine, config);
    final max = channel.id == 'rpm' ? config.rpmMax.toDouble() : channel.max;
    final fraction = v == null ? 0.0 : ((v - channel.min) / (max - channel.min)).clamp(0.0, 1.0);
    final valueSize = switch (size) { TileSize.small => 22.0, TileSize.medium => 34.0, TileSize.large => 44.0 };

    return Container(
      padding: EdgeInsets.all(size == TileSize.small ? 10 : 14),
      decoration: BoxDecoration(
        color: size == TileSize.small ? SD.surfaceHigh : SD.surface,
        borderRadius: BorderRadius.circular(size == TileSize.small ? 12 : SD.radius),
        border: Border.all(color: alert?.withValues(alpha: 0.7) ?? Colors.transparent, width: 1.5),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text(channel.label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
                color: SD.textFaint, fontSize: size == TileSize.small ? 10.5 : 12, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text.rich(TextSpan(children: [
            TextSpan(
              text: v == null ? '--' : channel.text(v),
              style: TextStyle(
                color: alert ?? SD.text,
                fontSize: valueSize,
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
            if (channel.unit.isNotEmpty)
              TextSpan(text: ' ${channel.unit}', style: TextStyle(color: SD.textDim, fontSize: valueSize * 0.42)),
          ])),
        ),
        if (size != TileSize.small && channel.format == null) ...[
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(
              value: fraction,
              minHeight: size == TileSize.large ? 10 : 7,
              backgroundColor: SD.outline,
              valueColor: AlwaysStoppedAnimation(alert ?? SD.accent),
            ),
          ),
        ],
      ]),
    );
  }
}
