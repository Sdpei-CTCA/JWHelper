import 'package:JWHelper/features/library/domain/library_book.dart';

/// Interlib OPAC 单册实时馆藏复本信息（来自 `GET /opac/api/holding/{bookrecno}`）。
class OpacHoldingItem {
  const OpacHoldingItem({
    required this.recno,
    required this.barcode,
    required this.callNo,
    this.curLibName = '',
    this.curLocalCode = '',
    this.curLocalName = '',
    this.stateCode = -1,
    this.stateName = '',
    this.totalLoanNum = 0,
    this.inDate = '',
  });

  final String recno;
  final String barcode;
  final String callNo;
  final String curLibName;
  final String curLocalCode;
  final String curLocalName;
  final int stateCode;
  final String stateName;
  final int totalLoanNum;
  final String inDate;

  /// `state == 2` 在 Interlib OPAC 中固定代表「在馆」。
  bool get isAvailable => stateCode == 2 || stateName == '在馆';

  /// 推断所属校区（济南 / 日照 / 空字符串表示通用或未知）。
  String get campus {
    final code = curLocalCode.toLowerCase();
    if (code.startsWith('jinan_') || curLocalName.contains('济南')) return '济南';
    if (code.startsWith('rizhao_') || curLocalName.contains('日照')) return '日照';
    return '';
  }

  /// 友好展示的书库名称。
  String get displayLocation {
    if (curLocalName.isNotEmpty) return curLocalName;
    if (curLocalCode.isNotEmpty) return curLocalCode;
    return curLibName.isNotEmpty ? curLibName : '馆藏书库';
  }
}

/// Interlib OPAC 书目编目详情（来自 `GET /opac/api/book/{bookrecno}`）。
class OpacBiblioInfo {
  const OpacBiblioInfo({
    required this.bookrecno,
    this.title = '',
    this.author = '',
    this.publisher = '',
    this.pubYear = '',
    this.isbn = '',
    this.classNo = '',
    this.page = '',
    this.price = '',
    this.subject = '',
    this.summary = '',
  });

  final String bookrecno;
  final String title;
  final String author;
  final String publisher;
  final String pubYear;
  final String isbn;
  final String classNo;
  final String page;
  final String price;
  final String subject;
  final String summary;

  /// 将主题词字符串拆分为独立标签（兼容分号、空格、中文顿号与短横线分隔）。
  List<String> get subjectTags {
    if (subject.trim().isEmpty) return const [];
    final raw = subject
        .split(RegExp(r'[;；,，、/\s]+'))
        .map((e) => e.trim())
        .where((e) => e.length >= 2)
        .toList();
    final seen = <String>{};
    return [
      for (final tag in raw)
        if (seen.add(tag)) tag,
    ];
  }
}

/// 聚合单本书的 OPAC 编目元数据与实时复本馆藏分布。
class OpacBookEnrichment {
  const OpacBookEnrichment({
    required this.bookrecno,
    this.fullCallNo = '',
    this.biblio,
    this.holdings = const [],
    required this.fetchedAt,
  });

  final String bookrecno;
  final String fullCallNo;
  final OpacBiblioInfo? biblio;
  final List<OpacHoldingItem> holdings;
  final DateTime fetchedAt;

  int get totalCount => holdings.length;
  int get availableCount => holdings.where((h) => h.isAvailable).length;

  /// 按当前课表校区优先排序复本（本校区在馆 -> 本校区其他 -> 其他校区在馆 -> 其他）。
  List<OpacHoldingItem> sortedHoldings({String preferredCampus = ''}) {
    final list = List<OpacHoldingItem>.from(holdings);
    list.sort((a, b) {
      int rank(OpacHoldingItem h) {
        final sameCampus =
            preferredCampus.isNotEmpty && h.campus == preferredCampus;
        if (sameCampus && h.isAvailable) return 0;
        if (sameCampus) return 1;
        if (h.isAvailable) return 2;
        return 3;
      }

      final cmp = rank(a).compareTo(rank(b));
      if (cmp != 0) return cmp;
      return a.displayLocation.compareTo(b.displayLocation);
    });
    return list;
  }

  /// 生成紧凑的单行馆藏位置摘要（供收藏书架、推荐卡片与找书清单展示）。
  String formatLocationSummary({String preferredCampus = ''}) {
    if (holdings.isEmpty) return '';
    final preferred = preferredCampus.trim();
    final campusMatches = preferred.isEmpty
        ? const <OpacHoldingItem>[]
        : holdings.where((h) => h.campus == preferred).toList(growable: false);

    final targetList = campusMatches.isNotEmpty ? campusMatches : holdings;
    final availableInTarget =
        targetList.where((h) => h.isAvailable).length;
    final primaryLocation = (targetList.firstWhere(
      (h) => h.isAvailable,
      orElse: () => targetList.first,
    )).displayLocation;

    if (campusMatches.isNotEmpty && campusMatches.length < holdings.length) {
      return '$primaryLocation 在馆 $availableInTarget/${targetList.length}（全馆 $availableCount/$totalCount）';
    }
    return '$primaryLocation 在馆 $availableCount/$totalCount';
  }
}

/// OPAC 馆藏热门借阅榜条目（来自 `GET /opac/ranking/bookLoanRank`）。
class OpacLoanRankEntry {
  const OpacLoanRankEntry({
    required this.rank,
    required this.bookrecno,
    required this.title,
    this.author = '',
    this.publisher = '',
    this.pubYear = '',
    this.loanCount = 0,
  });

  final int rank;
  final String bookrecno;
  final String title;
  final String author;
  final String publisher;
  final String pubYear;
  final int loanCount;

  LibraryBookSummary toSummary({String callNo = '', String isbn = ''}) {
    return LibraryBookSummary(
      title: title,
      author: author,
      publisher: publisher,
      callNo: callNo,
      bookrecno: bookrecno,
      isbn: isbn,
    );
  }

  factory OpacLoanRankEntry.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic v) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString().trim() ?? '') ?? 0;
    }

    return OpacLoanRankEntry(
      rank: parseInt(json['rank']),
      bookrecno: (json['bookrecno'] ?? '').toString().trim(),
      title: (json['title'] ?? '').toString().trim(),
      author: (json['author'] ?? '').toString().trim(),
      publisher: (json['publisher'] ?? '').toString().trim(),
      pubYear: (json['pubYear'] ?? '').toString().trim(),
      loanCount: parseInt(json['loanCount']),
    );
  }

  Map<String, dynamic> toJson() => {
        'rank': rank,
        'bookrecno': bookrecno,
        'title': title,
        'author': author,
        'publisher': publisher,
        'pubYear': pubYear,
        'loanCount': loanCount,
      };
}
