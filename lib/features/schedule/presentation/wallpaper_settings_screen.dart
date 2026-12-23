import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:provider/provider.dart';
import 'package:JWHelper/features/notice/presentation/notice_entry_button.dart';
import 'package:JWHelper/features/notice/presentation/notice_entry_style.dart';
import 'package:JWHelper/features/schedule/presentation/widgets/wallpaper_preview_section.dart';
import 'package:JWHelper/shared/theme/wallpaper_provider.dart';

class WallpaperSettingsScreen extends StatefulWidget {
  const WallpaperSettingsScreen({super.key});

  @override
  State<WallpaperSettingsScreen> createState() =>
      _WallpaperSettingsScreenState();
}

class _WallpaperSettingsScreenState extends State<WallpaperSettingsScreen> {
  final ImagePicker _picker = ImagePicker();
  bool _isLoading = false;

  Future<void> _pickImage() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 100,
      );

      if (image != null && mounted) {
        setState(() => _isLoading = true);

        final wallpaperProvider = context.read<WallpaperProvider>();
        await wallpaperProvider.setWallpaper(image.path);

        if (mounted) {
          setState(() => _isLoading = false);
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('壁纸设置成功！'),
              backgroundColor: Colors.green,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('选择图片失败: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  Future<void> _clearWallpaper() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('确认清除'),
        content: const Text('确定要清除壁纸吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('取消'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('确定'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      await context.read<WallpaperProvider>().clearWallpaper();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('壁纸已清除'),
            backgroundColor: Colors.blue,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final wallpaperProvider = context.watch<WallpaperProvider>();
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('课表外观自定义'),
        actions: [
          if (wallpaperProvider.wallpaperPath != null)
            IconButton(
              icon: const Icon(Icons.delete_outline),
              onPressed: _clearWallpaper,
              tooltip: '清除壁纸',
            ),
        ],
      ),
      body: _isLoading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
              children: [
                Card(
                  elevation: 0,
                  margin: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                    side: BorderSide(color: theme.dividerColor),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: WallpaperPreviewSection(provider: wallpaperProvider),
                  ),
                ),
                const SizedBox(height: 16),
                _AppearanceSectionCard(
                  icon: Icons.wallpaper_outlined,
                  title: '课表壁纸',
                  subtitle: '选择背景图片并调节淡化与显示位置',
                  child: _buildWallpaperSection(context, wallpaperProvider),
                ),
                const SizedBox(height: 16),
                _AppearanceSectionCard(
                  icon: Icons.layers_outlined,
                  title: '透明与层级',
                  subtitle: '控制课表页顶底栏透明延伸及课程卡片不透明度',
                  child: _buildTransparencySection(context, wallpaperProvider),
                ),
                const SizedBox(height: 16),
                _AppearanceSectionCard(
                  icon: Icons.palette_outlined,
                  title: '主题配色',
                  subtitle: '当前应用配色与预设主题方案',
                  child: _buildThemeColorSection(context, wallpaperProvider),
                ),
                const SizedBox(height: 16),
                const _AppearanceSectionCard(
                  icon: Icons.notifications_none,
                  title: '首页通知入口',
                  subtitle: '首页标题栏的「通知公告」入口样式',
                  child: _NoticeEntryStyleSection(),
                ),
              ],
            ),
    );
  }

  Widget _buildWallpaperSection(
    BuildContext context,
    WallpaperProvider provider,
  ) {
    final theme = Theme.of(context);
    final hasWallpaper = provider.wallpaperPath != null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: _pickImage,
                icon: const Icon(Icons.photo_library_outlined, size: 18),
                label: Text(hasWallpaper ? '更换壁纸' : '从相册选择壁纸'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
            if (hasWallpaper) ...[
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: _clearWallpaper,
                icon: const Icon(Icons.delete_outline, size: 18),
                label: const Text('清除'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ],
          ],
        ),
        if (!hasWallpaper) ...[
          const SizedBox(height: 10),
          Text(
            '选择图片作为课表背景后，可调节淡化程度、位置并自动提取主题色',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.6),
              height: 1.4,
            ),
          ),
        ] else ...[
          const SizedBox(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '壁纸淡化程度',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              Text(
                '${(provider.opacity * 100).toInt()}%',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: provider.primaryColor,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            '数值越大壁纸越淡，越利于看清文字',
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
              fontSize: 12,
            ),
          ),
          _ThemedOpacitySlider(
            color: provider.primaryColor,
            value: provider.opacity,
            min: 0.0,
            max: 1.0,
            divisions: 20,
            onChanged: (v) => provider.setOpacity(v, persist: false),
            onChangeEnd: (v) => provider.setOpacity(v, persist: true),
          ),
          const Divider(height: 20),
          _buildPanControlRow(context, provider),
        ],
      ],
    );
  }

  Widget _buildPanControlRow(
    BuildContext context,
    WallpaperProvider provider,
  ) {
    final theme = Theme.of(context);
    final primary = provider.primaryColor;

    Widget arrowBtn(IconData icon, VoidCallback onPressed, {String? tooltip}) {
      return Tooltip(
        message: tooltip ?? '',
        child: Material(
          color: primary.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(8),
          child: InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: onPressed,
            child: SizedBox(
              width: 36,
              height: 36,
              child: Icon(icon, color: primary, size: 18),
            ),
          ),
        ),
      );
    }

    final isCentered = provider.panX == 0.0 && provider.panY == 0.0;

    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '壁纸显示位置',
                style: theme.textTheme.bodyMedium
                    ?.copyWith(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 4),
              Text(
                '微调裁剪中心点，让画面主体避开文字区域',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                  fontSize: 12,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: isCentered ? null : provider.resetPan,
                icon: const Icon(Icons.center_focus_strong, size: 15),
                label: const Text('恢复居中'),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  visualDensity: VisualDensity.compact,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            arrowBtn(
              Icons.keyboard_arrow_up,
              () => provider.setPanY(provider.panY - 0.2),
              tooltip: '上移',
            ),
            const SizedBox(height: 4),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                arrowBtn(
                  Icons.keyboard_arrow_left,
                  () => provider.setPanX(provider.panX - 0.2),
                  tooltip: '左移',
                ),
                const SizedBox(width: 4),
                Tooltip(
                  message: '重置位置',
                  child: Material(
                    color: primary.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: provider.resetPan,
                      child: SizedBox(
                        width: 36,
                        height: 36,
                        child: Icon(
                          Icons.center_focus_strong,
                          color: primary.withValues(alpha: 0.65),
                          size: 16,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 4),
                arrowBtn(
                  Icons.keyboard_arrow_right,
                  () => provider.setPanX(provider.panX + 0.2),
                  tooltip: '右移',
                ),
              ],
            ),
            const SizedBox(height: 4),
            arrowBtn(
              Icons.keyboard_arrow_down,
              () => provider.setPanY(provider.panY + 0.2),
              tooltip: '下移',
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildTransparencySection(
    BuildContext context,
    WallpaperProvider provider,
  ) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          '顶栏与底栏不透明度',
          style:
              theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          '调整课表页标题栏与底部导航栏的不透明度，默认 90%，数值越小越透明',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.web_asset_outlined, size: 17, color: primary),
                const SizedBox(width: 8),
                Text(
                  '标题栏',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
            Text(
              '${(provider.appBarOpacity * 100).toInt()}%',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        _ThemedOpacitySlider(
          color: primary,
          value: provider.appBarOpacity,
          min: 0.0,
          max: 1.0,
          divisions: 20,
          onChanged: (v) => provider.setAppBarOpacity(v, persist: false),
          onChangeEnd: (v) => provider.setAppBarOpacity(v, persist: true),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.dock_outlined, size: 17, color: primary),
                const SizedBox(width: 8),
                Text(
                  '底部导航栏',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
            Text(
              '${(provider.navBarOpacity * 100).toInt()}%',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        _ThemedOpacitySlider(
          color: primary,
          value: provider.navBarOpacity,
          min: 0.0,
          max: 1.0,
          divisions: 20,
          onChanged: (v) => provider.setNavBarOpacity(v, persist: false),
          onChangeEnd: (v) => provider.setNavBarOpacity(v, persist: true),
        ),
        const Divider(height: 20),
        Text(
          '课程卡片不透明度',
          style:
              theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 4),
        Text(
          '数值越小越透明，可分别调节列表与网格课表卡片',
          style: theme.textTheme.bodySmall?.copyWith(
            color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.view_agenda, size: 17, color: primary),
                const SizedBox(width: 8),
                Text(
                  '列表模式',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
            Text(
              '${(provider.listCardOpacity * 100).toInt()}%',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        _ThemedOpacitySlider(
          color: primary,
          value: provider.listCardOpacity,
          min: 0.3,
          max: 1.0,
          divisions: 14,
          onChanged: (v) => provider.setListCardOpacity(v, persist: false),
          onChangeEnd: (v) => provider.setListCardOpacity(v, persist: true),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.grid_view, size: 17, color: primary),
                const SizedBox(width: 8),
                Text(
                  '网格模式',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
            Text(
              '${(provider.gridCardOpacity * 100).toInt()}%',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        _ThemedOpacitySlider(
          color: primary,
          value: provider.gridCardOpacity,
          min: 0.3,
          max: 1.0,
          divisions: 14,
          onChanged: (v) => provider.setGridCardOpacity(v, persist: false),
          onChangeEnd: (v) => provider.setGridCardOpacity(v, persist: true),
        ),
        const Divider(height: 20),
        Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '课表更多按钮',
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '自定义课表右下角悬浮按钮的大小与不透明度',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurface.withValues(alpha: 0.55),
                      fontSize: 12,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            SizedBox(
              width: WallpaperProvider.maxScheduleFabSize,
              height: WallpaperProvider.maxScheduleFabSize,
              child: Center(
                child: Opacity(
                  opacity: provider.scheduleFabOpacity,
                  child: Container(
                    width: provider.scheduleFabSize,
                    height: provider.scheduleFabSize,
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: primary.withValues(alpha: 0.28),
                      ),
                    ),
                    child: Icon(
                      Icons.apps_rounded,
                      color: theme.colorScheme.onPrimaryContainer,
                      size: (provider.scheduleFabSize * 0.44).clamp(16.0, 28.0),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.photo_size_select_large, size: 17, color: primary),
                const SizedBox(width: 8),
                Text(
                  '按钮大小',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
            Text(
              '${provider.scheduleFabSize.round()} dp',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        _ThemedOpacitySlider(
          color: primary,
          value: provider.scheduleFabSize,
          min: WallpaperProvider.minScheduleFabSize,
          max: WallpaperProvider.maxScheduleFabSize,
          divisions: 14,
          onChanged: (v) => provider.setScheduleFabSize(v, persist: false),
          onChangeEnd: (v) => provider.setScheduleFabSize(v, persist: true),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Row(
              children: [
                Icon(Icons.opacity_outlined, size: 17, color: primary),
                const SizedBox(width: 8),
                Text(
                  '按钮不透明度',
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w500),
                ),
              ],
            ),
            Text(
              '${(provider.scheduleFabOpacity * 100).round()}%',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: primary,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
        _ThemedOpacitySlider(
          color: primary,
          value: provider.scheduleFabOpacity,
          min: WallpaperProvider.minScheduleFabOpacity,
          max: WallpaperProvider.maxScheduleFabOpacity,
          divisions: 17,
          onChanged: (v) => provider.setScheduleFabOpacity(v, persist: false),
          onChangeEnd: (v) => provider.setScheduleFabOpacity(v, persist: true),
        ),
      ],
    );
  }

  Widget _buildThemeColorSection(
    BuildContext context,
    WallpaperProvider provider,
  ) {
    final theme = Theme.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            _buildColorChip('主色', provider.primaryColor),
            const SizedBox(width: 10),
            _buildColorChip('辅色', provider.secondaryColor),
            const SizedBox(width: 10),
            _buildColorChip('点缀', provider.accentColor),
          ],
        ),
        if (provider.hasExtractedColors) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: () async {
                await provider.restoreWallpaperColors();
                if (context.mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: const Text('已恢复壁纸原色'),
                      backgroundColor: provider.primaryColor,
                      duration: const Duration(seconds: 1),
                    ),
                  );
                }
              },
              icon: Icon(Icons.restore, color: provider.primaryColor, size: 18),
              label: Text(
                '使用壁纸提取原色',
                style: TextStyle(color: provider.primaryColor),
              ),
              style: OutlinedButton.styleFrom(
                side: BorderSide(
                  color: provider.primaryColor.withValues(alpha: 0.4),
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
            ),
          ),
        ],
        const Divider(height: 24),
        Text(
          '预设主题',
          style:
              theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 10),
        LayoutBuilder(
          builder: (context, constraints) {
            const spacing = 10.0;
            final tileWidth = (constraints.maxWidth - spacing * 2) / 3;
            return Wrap(
              spacing: spacing,
              runSpacing: spacing,
              children: WallpaperProvider.defaultThemes.entries.map((entry) {
                final key = entry.key;
                final t = entry.value;
                final color = t['color'] as Color;
                final name = t['name'] as String;
                final icon = t['icon'] as IconData;
                final isSelected = provider.activeDefaultThemeKey == key;

                return Material(
                  color: color.withValues(alpha: isSelected ? 0.16 : 0.08),
                  borderRadius: BorderRadius.circular(10),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(10),
                    onTap: () async {
                      await provider.applyDefaultTheme(key);
                      if (context.mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text('已应用「$name」主题'),
                            backgroundColor: color,
                            duration: const Duration(seconds: 1),
                          ),
                        );
                      }
                    },
                    child: Container(
                      width: tileWidth,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isSelected
                              ? color
                              : color.withValues(alpha: 0.2),
                          width: isSelected ? 1.5 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Icon(icon, color: color, size: 24),
                          const SizedBox(height: 6),
                          Text(
                            name,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                              color: color,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              }).toList(),
            );
          },
        ),
      ],
    );
  }

  Widget _buildColorChip(String label, Color color) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.3)),
        ),
        child: Column(
          children: [
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.3),
                    blurRadius: 4,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(
              label,
              style: TextStyle(
                fontSize: 12,
                color: color,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AppearanceSectionCard extends StatelessWidget {
  const _AppearanceSectionCard({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final primary = theme.colorScheme.primary;

    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: theme.dividerColor),
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: primary.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Icon(icon, size: 18, color: primary),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurface
                              .withValues(alpha: 0.55),
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            child,
          ],
        ),
      ),
    );
  }
}

class _ThemedOpacitySlider extends StatelessWidget {
  const _ThemedOpacitySlider({
    required this.color,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final Color color;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return SliderTheme(
      data: SliderThemeData(
        activeTrackColor: color,
        inactiveTrackColor: color.withValues(alpha: 0.2),
        thumbColor: color,
        overlayColor: color.withValues(alpha: 0.1),
        valueIndicatorColor: color,
        valueIndicatorTextStyle: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.bold,
        ),
      ),
      child: Slider(
        value: value,
        min: min,
        max: max,
        divisions: divisions,
        label: '${(value * 100).toInt()}%',
        onChanged: onChanged,
        onChangeEnd: onChangeEnd,
      ),
    );
  }
}

/// 通知入口样式区独立组件：仅本区订阅 [NoticeEntryStyleProvider]，
/// 切换胶囊/铃铛形态时不会重绘顶部的双手机预览框。
class _NoticeEntryStyleSection extends StatelessWidget {
  const _NoticeEntryStyleSection();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final style = context.watch<NoticeEntryStyleProvider?>();
    final mode = style?.mode ?? NoticeEntryMode.capsule;
    final fill = style?.fill ?? NoticeEntryFill.tint;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: theme.colorScheme.surfaceContainerHighest
                .withValues(alpha: 0.35),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.dividerColor),
          ),
          child: Row(
            children: [
              Icon(
                Icons.arrow_back,
                size: 16,
                color: theme.colorScheme.onSurface.withValues(alpha: 0.3),
              ),
              const SizedBox(width: 8),
              Text(
                '教务小助手',
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w500,
                  color: theme.colorScheme.onSurface,
                ),
              ),
              const Spacer(),
              NoticeEntryButton(
                unread: 3,
                mode: mode,
                fill: fill,
                onTap: () {},
                compact: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<NoticeEntryMode>(
            segments: const [
              ButtonSegment(
                value: NoticeEntryMode.capsule,
                label: Text('铃铛 + 公告'),
              ),
              ButtonSegment(
                value: NoticeEntryMode.icon,
                label: Text('仅铃铛'),
              ),
            ],
            selected: {mode},
            showSelectedIcon: false,
            onSelectionChanged: (values) => style?.setMode(values.first),
          ),
        ),
        if (mode == NoticeEntryMode.capsule) ...[
          const SizedBox(height: 10),
          SizedBox(
            width: double.infinity,
            child: SegmentedButton<NoticeEntryFill>(
              segments: const [
                ButtonSegment(
                  value: NoticeEntryFill.tint,
                  label: Text('浅色底'),
                ),
                ButtonSegment(
                  value: NoticeEntryFill.solid,
                  label: Text('主题色'),
                ),
              ],
              selected: {fill},
              showSelectedIcon: false,
              onSelectionChanged: (values) => style?.setFill(values.first),
            ),
          ),
        ],
      ],
    );
  }
}
