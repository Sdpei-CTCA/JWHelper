import 'dart:typed_data';

import 'package:JWHelper/features/notice/domain/school_calendar_item.dart';

/// 校历数据源。
abstract class SchoolCalendarSource {
  /// 注入统一认证票据。每次请求前由状态层同步最新凭据。
  void updateCredentials({
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  });

  /// 拉取校历列表。
  Future<List<SchoolCalendarItem>> fetchCalendarList();

  /// 下载校历图片字节（或解码内联 Data URI）。
  Future<Uint8List?> fetchImageBytes(String imageSource);
}
