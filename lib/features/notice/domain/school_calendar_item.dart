import 'package:flutter/foundation.dart';

/// 一份校历条目。
///
/// 来自学校融合门户 `pubfilestor.sdpei.edu.cn/MergePortal/query/getSchoolCalendarList`。
/// 列表接口直接返回标题、学校与包含 `<img>` 的 HTML 片段，图片地址可能是外链 URL
/// （如 `cloudtopapi.sdpei.edu.cn` / `static.sdpei.edu.cn`）或内联 Base64 Data URI。
@immutable
class SchoolCalendarItem {
  const SchoolCalendarItem({
    required this.title,
    this.school = '',
    this.imageSources = const [],
  });

  final String title;
  final String school;

  /// 按正文出现顺序提取的图片地址列表（绝对 HTTP/HTTPS URL 或 `data:image/...`）。
  final List<String> imageSources;

  bool get hasImage => imageSources.isNotEmpty;

  String get primaryImageSource => imageSources.isNotEmpty ? imageSources.first : '';

  @override
  bool operator ==(Object other) {
    return other is SchoolCalendarItem &&
        other.title == title &&
        other.school == school &&
        listEquals(other.imageSources, imageSources);
  }

  @override
  int get hashCode => Object.hash(title, school, Object.hashAll(imageSources));
}
