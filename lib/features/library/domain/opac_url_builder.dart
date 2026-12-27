import 'package:JWHelper/core/constants/campus_config.dart';

/// Interlib OPAC（图创 V3.5.7）书库馆藏代码条目。
class OpacLocationCode {
  const OpacLocationCode({
    required this.campus,
    required this.code,
    required this.name,
  });

  final String campus;
  final String code;
  final String name;
}

/// 山东体育学院 Interlib OPAC 检索链接构造器与馆藏代码目录。
class OpacUrlBuilder {
  const OpacUrlBuilder._();

  static String get opacBaseUrl => '${CampusConfig.opacBaseUrl}/opac/';
  static String get opacSearchPath => '${CampusConfig.opacBaseUrl}/opac/search';

  /// 实测自 `lib.sdpei.edu.cn:8088/opac/` 首页的分馆与书库馆藏代码。
  static const List<OpacLocationCode> campusLocations = [
    OpacLocationCode(campus: '济南', code: 'jinan_sk', name: '济南_书库'),
    OpacLocationCode(campus: '济南', code: 'jinan_gj', name: '济南_工具书库'),
    OpacLocationCode(campus: '济南', code: 'jinan_ww', name: '济南_外文书库'),
    OpacLocationCode(campus: '济南', code: 'jinan_dc', name: '济南_典藏'),
    OpacLocationCode(campus: '济南', code: 'jinan_jc', name: '济南_教材'),
    OpacLocationCode(campus: '济南', code: 'jinan_qk', name: '济南_期刊'),
    OpacLocationCode(campus: '济南', code: 'jinan_wqk', name: '济南_外文期刊'),
    OpacLocationCode(campus: '济南', code: 'jinan_bz', name: '济南_报纸'),
    OpacLocationCode(campus: '济南', code: 'jinan_gp', name: '济南_光盘磁带'),
    OpacLocationCode(campus: '日照', code: 'rizhao_sk', name: '日照_书库'),
    OpacLocationCode(campus: '日照', code: 'rizhao_qk', name: '日照_期刊'),
    OpacLocationCode(campus: '日照', code: 'rizhao_bz', name: '日照_报纸'),
    OpacLocationCode(campus: '通用', code: '999_ZWSK', name: '中文书库'),
    OpacLocationCode(campus: '通用', code: '999_XWSK', name: '西文书库'),
    OpacLocationCode(campus: '通用', code: '999_ZWQK', name: '期刊阅览室'),
    OpacLocationCode(campus: '通用', code: '999_ZWGJ', name: '中文工具'),
  ];

  /// 构造 OPAC 检索页链接；未传 [query] 时返回 OPAC 首页。
  static Uri buildSearchUri({
    required String query,
    String searchWay = 'title',
    bool hasHoldingOnly = false,
    List<String> curLocals = const [],
  }) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return Uri.parse(opacBaseUrl);
    }

    final params = <String, String>{
      'q': trimmed,
      'searchWay': searchWay,
      'searchSource': 'reader',
      if (hasHoldingOnly) 'hasholding': '1',
      if (curLocals.isNotEmpty) 'f_curlocal': curLocals.join(','),
    };
    return Uri.parse(opacSearchPath).replace(queryParameters: params);
  }

  /// 为单本书构造精准的 OPAC 馆藏查询链接：
  /// 优先使用清洗后长度 >= 9 的 ISBN，否则回退为清理校区尾注后的题名。
  static Uri buildBookHoldingUri({
    String? isbn,
    required String title,
  }) {
    final rawIsbn = (isbn ?? '').trim();
    final cleanedIsbn = rawIsbn.replaceAll(RegExp(r'[^0-9Xx]'), '');
    if (cleanedIsbn.length >= 9) {
      return buildSearchUri(
        query: rawIsbn,
        searchWay: 'isbn',
      );
    }

    final cleanedTitle = cleanBookTitle(title);
    return buildSearchUri(
      query: cleanedTitle.isNotEmpty ? cleanedTitle : title.trim(),
      searchWay: 'title',
    );
  }

  /// 去掉书名尾部常见的校区备注（如 `.(日照)`、`（济南）`）。
  static String cleanBookTitle(String title) {
    return title
        .replaceAll(RegExp(r'[\.．]\s*[\(（](?:日照|济南)[\)）]\s*$'), '')
        .replaceAll(RegExp(r'\s*[\(（](?:日照|济南)[\)）]\s*$'), '')
        .trim();
  }

  /// 从 OPAC 详情页 URL（如 `https://lib.sdpei.edu.cn:8088/opac/book/201094`）提取 `bookrecno`。
  static String? extractBookrecno(String? rawUrl) {
    if (rawUrl == null || rawUrl.trim().isEmpty) return null;
    final match = RegExp(
      r'/opac/book/(\d+)(?:[/?#]|$)',
      caseSensitive: false,
    ).firstMatch(rawUrl);
    return match?.group(1);
  }
}
