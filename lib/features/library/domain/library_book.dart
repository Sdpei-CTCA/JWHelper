/// 智慧山体图书馆检索列表条目（对应 `rid=getBookInfoByInput`）。
///
/// 注意：智慧山体中台返回的 `CALL_NO` 实际仅为中图分类号（如 `B-49`、`G804.6`），
/// 并不包含完整索书号的种次号；`OKNUM` 也经常返回 `0`，实时在架与完整索书号需以 OPAC 为准。
class LibraryBookSummary {
  const LibraryBookSummary({
    required this.title,
    this.author = '',
    this.publisher = '',
    this.callNo = '',
    this.availableCount = 0,
    this.totalCount = 0,
    this.bookrecno = '',
    this.isbn = '',
  });

  final String title;
  final String author;
  final String publisher;
  final String callNo;
  final int availableCount;
  final int totalCount;

  /// Interlib OPAC 书目记录号（对应智慧山体详情接口的 `PROP_NO`）。
  final String bookrecno;

  /// 已知 ISBN（来自详情匹配、OPAC 编目或热门榜补齐）。
  final String isbn;

  /// 构造跨收藏/推荐/OPAC 缓存的稳定主键。
  static String buildStableKey({
    String bookrecno = '',
    required String title,
    String callNo = '',
  }) {
    final rec = bookrecno.trim();
    if (rec.isNotEmpty) return 'recno:$rec';
    final cleanedTitle = title
        .replaceAll(RegExp(r'[\.．]\s*[\(（](?:日照|济南)[\)）]\s*$'), '')
        .replaceAll(RegExp(r'\s*[\(（](?:日照|济南)[\)）]\s*$'), '')
        .replaceAll(RegExp(r'\s+'), '')
        .toLowerCase();
    return 'book:$cleanedTitle|${callNo.trim().toUpperCase()}';
  }

  String get stableKey => buildStableKey(
        bookrecno: bookrecno,
        title: title,
        callNo: callNo,
      );

  LibraryBookSummary copyWith({
    String? title,
    String? author,
    String? publisher,
    String? callNo,
    int? availableCount,
    int? totalCount,
    String? bookrecno,
    String? isbn,
  }) {
    return LibraryBookSummary(
      title: title ?? this.title,
      author: author ?? this.author,
      publisher: publisher ?? this.publisher,
      callNo: callNo ?? this.callNo,
      availableCount: availableCount ?? this.availableCount,
      totalCount: totalCount ?? this.totalCount,
      bookrecno: bookrecno ?? this.bookrecno,
      isbn: isbn ?? this.isbn,
    );
  }

  /// 根据书名后缀推断可能的校区提示（如 `.(日照)` / `（济南）`）。
  String? get campusHint {
    if (title.contains('日照')) return '日照';
    if (title.contains('济南')) return '济南';
    return null;
  }

  /// 根据中图分类号映射中文大类名称，用于书籍封面徽章与详情标签展示。
  String get clcCategory => resolveClcCategory(callNo);

  /// 清理书名尾部的校区标记，用于更精准地跳转到 OPAC 检索。
  String get cleanTitle {
    return title
        .replaceAll(RegExp(r'[\.．]\s*[\(（](?:日照|济南)[\)）]\s*$'), '')
        .replaceAll(RegExp(r'\s*[\(（](?:日照|济南)[\)）]\s*$'), '')
        .trim();
  }

  /// 根据中图分类号首字母/二级类目映射常见中文大类名称。
  static String resolveClcCategory(String rawCallNo) {
    final normalized = rawCallNo.trim().toUpperCase();
    if (normalized.isEmpty) return '综合馆藏';
    if (normalized.startsWith('G8')) return '体育科学';
    return switch (normalized[0]) {
      'A' => '马列毛邓',
      'B' => '哲学宗教',
      'C' => '社会科学',
      'D' => '政治法律',
      'E' => '军事',
      'F' => '经济',
      'G' => '文教体育',
      'H' => '语言文字',
      'I' => '文学',
      'J' => '艺术',
      'K' => '历史地理',
      'N' => '自然科学',
      'O' => '数理化学',
      'P' => '天文地球',
      'Q' => '生物科学',
      'R' => '医药卫生',
      'S' => '农业科学',
      'T' => '工业技术',
      'U' => '交通运输',
      'V' => '航空航天',
      'X' => '环境安全',
      'Z' => '综合性图书',
      _ => '馆藏图书',
    };
  }

  factory LibraryBookSummary.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic v) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString().trim() ?? '') ?? 0;
    }

    return LibraryBookSummary(
      title: (json['M_TITLE'] ?? '').toString().trim(),
      author: (json['M_AUTHOR'] ?? '').toString().trim(),
      publisher: (json['M_PUBLISHER'] ?? '').toString().trim(),
      callNo: (json['CALL_NO'] ?? '').toString().trim(),
      availableCount: parseInt(json['OKNUM']),
      totalCount: parseInt(json['SUMNUM']),
      bookrecno: (json['BOOKRECNO'] ?? json['PROP_NO'] ?? json['bookrecno'] ?? '')
          .toString()
          .trim(),
      isbn: (json['M_ISBN'] ?? json['isbn'] ?? '').toString().trim(),
    );
  }

  Map<String, dynamic> toJson() => {
        'M_TITLE': title,
        'M_AUTHOR': author,
        'M_PUBLISHER': publisher,
        'CALL_NO': callNo,
        'OKNUM': availableCount,
        'SUMNUM': totalCount,
        if (bookrecno.isNotEmpty) 'BOOKRECNO': bookrecno,
        if (isbn.isNotEmpty) 'M_ISBN': isbn,
      };
}

/// 智慧山体图书馆详情接口中的单条藏书/复本记录（对应 `rid=showBookInfoByCallNo` 的 `data` 元素）。
class LibraryBookCopy {
  const LibraryBookCopy({
    required this.title,
    this.author = '',
    this.publisher = '',
    this.callNo = '',
    this.isbn = '',
    this.pubYear = '',
    this.price = '',
    this.propNo = '',
    this.flh = '',
    this.bookStatCode = '',
    this.barCode = '',
    this.inDate = '',
  });

  final String title;
  final String author;
  final String publisher;
  final String callNo;
  final String isbn;
  final String pubYear;
  final String price;
  final String propNo;
  final String flh;
  final String bookStatCode;
  final String barCode;
  final String inDate;

  /// 去除连字符与空格后的 ISBN（保留数字与校验位 `X`），供 OPAC ISBN 检索与复制。
  String get cleanIsbn {
    return isbn.replaceAll(RegExp(r'[^0-9Xx]'), '').toUpperCase();
  }

  factory LibraryBookCopy.fromJson(Map<String, dynamic> json) {
    return LibraryBookCopy(
      title: (json['M_TITLE'] ?? '').toString().trim(),
      author: (json['M_AUTHOR'] ?? '').toString().trim(),
      publisher: (json['M_PUBLISHER'] ?? '').toString().trim(),
      callNo: (json['CALL_NO'] ?? '').toString().trim(),
      isbn: (json['M_ISBN'] ?? '').toString().trim(),
      pubYear: (json['M_PUB_YEAR'] ?? '').toString().trim(),
      price: (json['PRICE'] ?? '').toString().trim(),
      propNo: (json['PROP_NO'] ?? '').toString().trim(),
      flh: (json['FLH'] ?? '').toString().trim(),
      bookStatCode: (json['BOOK_STAT_CODE'] ?? '').toString().trim(),
      barCode: (json['BAR_CODE'] ?? '').toString().trim(),
      inDate: (json['IN_DATE'] ?? '').toString().trim(),
    );
  }

  LibraryBookSummary toSummary() {
    return LibraryBookSummary(
      title: title,
      author: author,
      publisher: publisher,
      callNo: callNo,
      bookrecno: propNo,
      isbn: isbn,
    );
  }
}

/// 客户端精准匹配后的书籍详情模型。
///
/// 智慧山体官方 `showBookInfoByCallNo` 会返回同分类号下的全部书籍，且其 `basic`
/// 字段固定取 `data[0]`，容易显示错书。此模型仅保留真正匹配目标书籍的复本，
/// 并将其余书目分离为 [relatedBooks]。
class LibraryBookDetail {
  const LibraryBookDetail({
    required this.summary,
    this.matchedCopies = const [],
    this.primaryCopy,
    this.relatedBooks = const [],
    this.libStateMap = const {},
  });

  final LibraryBookSummary summary;
  final List<LibraryBookCopy> matchedCopies;
  final LibraryBookCopy? primaryCopy;
  final List<LibraryBookCopy> relatedBooks;
  final Map<String, String> libStateMap;

  /// 首选用于展示与 OPAC 检索的 ISBN；未匹配或无 ISBN 时返回空字符串。
  String get effectiveIsbn => primaryCopy?.isbn.trim() ?? '';

  /// 查询藏书状态码对应的中文含义，未命中时引导用户以 OPAC 为准。
  String statusLabelFor(String code) {
    final trimmed = code.trim();
    if (trimmed.isEmpty) return '馆藏状态请以 OPAC 为准';
    return libStateMap[trimmed] ?? '馆藏状态请以 OPAC 为准';
  }
}
