/// 智慧山体「我的借阅」顶部统计数据（对应 `rid=showMyBorrowInfo`）。
class BorrowSummary {
  const BorrowSummary({
    this.noReturn = 0,
    this.nearToEnd = 0,
    this.overdue = 0,
    this.overdueMoney = 0.0,
    this.serverDate,
    this.updatedAt,
  });

  /// 当前在借未还数量。
  final int noReturn;

  /// 即将到期数量。
  final int nearToEnd;

  /// 已逾期数量。
  final int overdue;

  /// 逾期欠费金额（元）。
  final double overdueMoney;

  /// 服务端返回的当前日期（如 `2026-12-26`）。
  final String? serverDate;

  /// 本地数据更新时间戳。
  final DateTime? updatedAt;

  BorrowSummary copyWith({
    int? noReturn,
    int? nearToEnd,
    int? overdue,
    double? overdueMoney,
    String? serverDate,
    DateTime? updatedAt,
  }) {
    return BorrowSummary(
      noReturn: noReturn ?? this.noReturn,
      nearToEnd: nearToEnd ?? this.nearToEnd,
      overdue: overdue ?? this.overdue,
      overdueMoney: overdueMoney ?? this.overdueMoney,
      serverDate: serverDate ?? this.serverDate,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  factory BorrowSummary.fromJson(Map<String, dynamic> json) {
    int parseInt(dynamic v) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString().trim() ?? '') ?? 0;
    }

    double parseDouble(dynamic v) {
      if (v is double) return v;
      if (v is num) return v.toDouble();
      return double.tryParse(v?.toString().trim() ?? '') ?? 0.0;
    }

    DateTime? parseUpdatedAt(dynamic v) {
      if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
      if (v is String && v.isNotEmpty) return DateTime.tryParse(v);
      return null;
    }

    final rawDate = json['serverDate'] ?? json['date'];
    return BorrowSummary(
      noReturn: parseInt(json['noReturn']),
      nearToEnd: parseInt(json['nearToEnd']),
      overdue: parseInt(json['overdue']),
      overdueMoney: parseDouble(json['overdueMoney']),
      serverDate: rawDate?.toString().trim().isNotEmpty == true
          ? rawDate.toString().trim()
          : null,
      updatedAt: parseUpdatedAt(json['updatedAt']),
    );
  }

  Map<String, dynamic> toJson() => {
        'noReturn': noReturn,
        'nearToEnd': nearToEnd,
        'overdue': overdue,
        'overdueMoney': overdueMoney,
        if (serverDate != null) 'serverDate': serverDate,
        if (updatedAt != null) 'updatedAt': updatedAt!.millisecondsSinceEpoch,
      };
}

/// 智慧山体借阅记录条目（对应 `rid=showMyBorrowList` 的 `data` 元素）。
///
/// 由于抓包样本中账号无借阅记录，`fromJson` 对常见字段名做防御性多候选解析。
class BorrowRecord {
  const BorrowRecord({
    this.id = '',
    required this.title,
    this.author = '',
    this.callNo = '',
    this.barCode = '',
    this.location = '',
    this.borrowDate = '',
    this.dueDate = '',
    this.returnDate = '',
    this.renewCount = 0,
    this.isReturned = false,
  });

  final String id;
  final String title;
  final String author;
  final String callNo;
  final String barCode;
  final String location;
  final String borrowDate;
  final String dueDate;
  final String returnDate;
  final int renewCount;
  final bool isReturned;

  /// 计算距离应还日期的剩余天数（负数表示已逾期），无法解析时返回 null。
  int? daysRemaining(DateTime referenceDate) {
    final parsed = _parseFlexibleDate(dueDate);
    if (parsed == null) return null;
    final refDay = DateTime(
      referenceDate.year,
      referenceDate.month,
      referenceDate.day,
    );
    final dueDay = DateTime(parsed.year, parsed.month, parsed.day);
    return dueDay.difference(refDay).inDays;
  }

  static DateTime? _parseFlexibleDate(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    // 兼容 `2026-12-30`、`2026-12-30 12:00:00`、`2026/12/30`、`20261230`
    final direct = DateTime.tryParse(trimmed.replaceAll('/', '-'));
    if (direct != null) return direct;
    final compact = RegExp(r'^(\d{4})(\d{2})(\d{2})').firstMatch(trimmed);
    if (compact != null) {
      final y = int.tryParse(compact.group(1)!);
      final m = int.tryParse(compact.group(2)!);
      final d = int.tryParse(compact.group(3)!);
      if (y != null && m != null && d != null) {
        return DateTime(y, m, d);
      }
    }
    return null;
  }

  factory BorrowRecord.fromJson(
    Map<String, dynamic> json, {
    bool defaultReturned = false,
  }) {
    String pickString(List<String> keys) {
      for (final key in keys) {
        final raw = json[key];
        if (raw == null) continue;
        final text = raw.toString().trim();
        if (text.isNotEmpty) return text;
      }
      return '';
    }

    int parseInt(List<String> keys) {
      final raw = pickString(keys);
      return int.tryParse(raw) ?? 0;
    }

    final rawStatus = pickString(const ['STATUS', 'STATE', 'RETURN_STATE']);
    final isReturned = defaultReturned ||
        rawStatus == '1' ||
        rawStatus.contains('已还') ||
        rawStatus.contains('归还');

    final title = pickString(const [
      'M_TITLE',
      'TITLE',
      'BOOK_NAME',
      'BOOKNAME',
      'NAME',
      'title',
    ]);

    return BorrowRecord(
      id: pickString(const [
        'PROP_NO',
        'BAR_CODE',
        'BARCODE',
        'ID',
        'REC_NO',
        'LEND_ID',
        'id',
      ]),
      title: title.isEmpty ? '未命名图书' : title,
      author: pickString(const ['M_AUTHOR', 'AUTHOR', 'author']),
      callNo: pickString(const ['CALL_NO', 'CALLNO', 'SS_NO', 'callNo']),
      barCode: pickString(const ['BAR_CODE', 'BARCODE', 'barCode']),
      location: pickString(const [
        'LOCATION',
        'LOCAL_NAME',
        'CUR_LOCAL',
        'LIB_NAME',
        'HOLDING_LOCAL',
        'location',
      ]),
      borrowDate: pickString(const [
        'LOAN_DATE',
        'BORROW_DATE',
        'LEND_DATE',
        'OUT_DATE',
        'START_DATE',
        'borrowDate',
      ]),
      dueDate: pickString(const [
        'NORM_RET_DATE',
        'SHOULD_RETURN_DATE',
        'DUE_DATE',
        'RETURN_DATE',
        'END_DATE',
        'PLAN_RETURN_DATE',
        'dueDate',
      ]),
      returnDate: pickString(const [
        'ACTUAL_RET_DATE',
        'REAL_RETURN_DATE',
        'BACK_DATE',
        'RET_DATE',
        'returnDate',
      ]),
      renewCount: parseInt(const [
        'RENEW_COUNT',
        'RENEW_NUM',
        'RENEW_TIMES',
        'renewCount',
      ]),
      isReturned: isReturned ||
          (json['isReturned'] == true || json['isReturned'] == 'true'),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'author': author,
        'callNo': callNo,
        'barCode': barCode,
        'location': location,
        'borrowDate': borrowDate,
        'dueDate': dueDate,
        'returnDate': returnDate,
        'renewCount': renewCount,
        'isReturned': isReturned,
      };
}
