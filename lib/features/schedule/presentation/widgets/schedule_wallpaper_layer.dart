import 'dart:io';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/shared/theme/wallpaper_provider.dart';

/// 独立壁纸背景层：精准订阅壁纸路径/不透明度/对齐，用 Image 原生 opacity + RepaintBoundary
/// 彻底消除全屏 Opacity saveLayer() 与滚动/抖动触发的背景重绘。
class ScheduleWallpaperLayer extends StatelessWidget {
  const ScheduleWallpaperLayer({super.key});

  @override
  Widget build(BuildContext context) {
    final wp = context.select<
        WallpaperProvider,
        ({String? path, double opacity, Alignment alignment})>(
      (w) => (
        path: w.wallpaperPath,
        opacity: w.opacity,
        alignment: w.wallpaperAlignment,
      ),
    );
    if (wp.path == null) return const SizedBox.shrink();

    final cacheWidth = (MediaQuery.sizeOf(context).width *
            MediaQuery.devicePixelRatioOf(context))
        .round();

    return Positioned.fill(
      child: RepaintBoundary(
        child: Image.file(
          File(wp.path!),
          fit: BoxFit.cover,
          alignment: wp.alignment,
          opacity: AlwaysStoppedAnimation<double>(
            (1.0 - wp.opacity).clamp(0.0, 1.0),
          ),
          gaplessPlayback: true,
          cacheWidth: cacheWidth,
          filterQuality: FilterQuality.low,
          errorBuilder: (_, __, ___) => const SizedBox.shrink(),
        ),
      ),
    );
  }
}
