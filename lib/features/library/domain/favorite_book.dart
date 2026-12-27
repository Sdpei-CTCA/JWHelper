import 'package:JWHelper/features/library/domain/library_book.dart';

/// 收藏图书的阅读状态分层（对应 3D 书架分层展示）。
enum ReadingStatus {
  reading(label: '在读', shortLabel: '在读'),
  wantToRead(label: '想读', shortLabel: '想读'),
  finished(label: '已读', shortLabel: '已读');

  const ReadingStatus({
    required this.label,
    required this.shortLabel,
  });

  final String label;
  final String shortLabel;

  static ReadingStatus fromName(String? raw) {
    return ReadingStatus.values.firstWhere(
      (e) => e.name == raw,
      orElse: () => ReadingStatus.wantToRead,
    );
  }
}

/// 用户收藏到本地书架的图书条目。
class FavoriteBook {
  const FavoriteBook({
    required this.id,
    required this.title,
    this.author = '',
    this.publisher = '',
    this.callNo = '',
    this.fullCallNo = '',
    this.isbn = '',
    this.bookrecno = '',
    this.subject = '',
    this.status = ReadingStatus.wantToRead,
    this.note = '',
    this.locationSummary = '',
    this.availableCount,
    this.totalCount,
    required this.addedAt,
    required this.updatedAt,
    this.holdingUpdatedAt,
  });

  final String id;
  final String title;
  final String author;
  final String publisher;
  final String callNo;
  final String fullCallNo;
  final String isbn;
  final String bookrecno;
  final String subject;
  final ReadingStatus status;
  final String note;
  final String locationSummary;
  final int? availableCount;
  final int? totalCount;
  final DateTime addedAt;
  final DateTime updatedAt;
  final DateTime? holdingUpdatedAt;

  /// 优先展示 OPAC 完整索书号，否则回退为分类号。
  String get displayCallNo =>
      fullCallNo.trim().isNotEmpty ? fullCallNo.trim() : callNo.trim();

  bool get hasHoldingSnapshot => totalCount != null && totalCount! > 0;

  bool get isAvailable => (availableCount ?? 0) > 0;

  LibraryBookSummary toSummary() {
    return LibraryBookSummary(
      title: title,
      author: author,
      publisher: publisher,
      callNo: callNo.isNotEmpty ? callNo : fullCallNo.split('/').first,
      availableCount: availableCount ?? 0,
      totalCount: totalCount ?? 0,
      bookrecno: bookrecno,
      isbn: isbn,
    );
  }

  FavoriteBook copyWith({
    String? id,
    String? title,
    String? author,
    String? publisher,
    String? callNo,
    String? fullCallNo,
    String? isbn,
    String? bookrecno,
    String? subject,
    ReadingStatus? status,
    String? note,
    String? locationSummary,
    int? availableCount,
    int? totalCount,
    DateTime? addedAt,
    DateTime? updatedAt,
    DateTime? holdingUpdatedAt,
  }) {
    return FavoriteBook(
      id: id ?? this.id,
      title: title ?? this.title,
      author: author ?? this.author,
      publisher: publisher ?? this.publisher,
      callNo: callNo ?? this.callNo,
      fullCallNo: fullCallNo ?? this.fullCallNo,
      isbn: isbn ?? this.isbn,
      bookrecno: bookrecno ?? this.bookrecno,
      subject: subject ?? this.subject,
      status: status ?? this.status,
      note: note ?? this.note,
      locationSummary: locationSummary ?? this.locationSummary,
      availableCount: availableCount ?? this.availableCount,
      totalCount: totalCount ?? this.totalCount,
      addedAt: addedAt ?? this.addedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      holdingUpdatedAt: holdingUpdatedAt ?? this.holdingUpdatedAt,
    );
  }

  factory FavoriteBook.fromJson(Map<String, dynamic> json) {
    int? parseNullableInt(dynamic v) {
      if (v == null) return null;
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v.toString().trim());
    }

    DateTime parseDate(dynamic v, DateTime fallback) {
      if (v is int) return DateTime.fromMillisecondsSinceEpoch(v);
      if (v is String && v.isNotEmpty) {
        return DateTime.tryParse(v) ?? fallback;
      }
      return fallback;
    }

    final now = DateTime.now();
    final addedAt = parseDate(json['addedAt'], now);
    final updatedAt = parseDate(json['updatedAt'], addedAt);
    final holdingUpdatedRaw = json['holdingUpdatedAt'];

    return FavoriteBook(
      id: (json['id'] ?? '').toString().trim(),
      title: (json['title'] ?? '').toString().trim(),
      author: (json['author'] ?? '').toString().trim(),
      publisher: (json['publisher'] ?? '').toString().trim(),
      callNo: (json['callNo'] ?? '').toString().trim(),
      fullCallNo: (json['fullCallNo'] ?? '').toString().trim(),
      isbn: (json['isbn'] ?? '').toString().trim(),
      bookrecno: (json['bookrecno'] ?? '').toString().trim(),
      subject: (json['subject'] ?? '').toString().trim(),
      status: ReadingStatus.fromName(json['status']?.toString()),
      note: (json['note'] ?? '').toString(),
      locationSummary: (json['locationSummary'] ?? '').toString().trim(),
      availableCount: parseNullableInt(json['availableCount']),
      totalCount: parseNullableInt(json['totalCount']),
      addedAt: addedAt,
      updatedAt: updatedAt,
      holdingUpdatedAt: holdingUpdatedRaw == null
          ? null
          : parseDate(holdingUpdatedRaw, updatedAt),
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'author': author,
        'publisher': publisher,
        'callNo': callNo,
        'fullCallNo': fullCallNo,
        'isbn': isbn,
        'bookrecno': bookrecno,
        'subject': subject,
        'status': status.name,
        'note': note,
        'locationSummary': locationSummary,
        if (availableCount != null) 'availableCount': availableCount,
        if (totalCount != null) 'totalCount': totalCount,
        'addedAt': addedAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
        if (holdingUpdatedAt != null)
          'holdingUpdatedAt': holdingUpdatedAt!.millisecondsSinceEpoch,
      };

  /// 生成一键复制的「去图书馆找书清单」文本。
  static String formatFindList(List<FavoriteBook> books) {
    if (books.isEmpty) return '';
    final buf = StringBuffer('📚 图书馆找书清单（共 ${books.length} 本）\n');
    for (var i = 0; i < books.length; i++) {
      final b = books[i];
      final callText = b.displayCallNo.isNotEmpty ? b.displayCallNo : '待查索书号';
      final locPart = b.locationSummary.isNotEmpty ? ' · ${b.locationSummary}' : '';
      buf.writeln('${i + 1}.《${b.title}》[${b.status.label}]');
      buf.writeln('   索书号：$callText$locPart');
      if (b.note.trim().isNotEmpty) {
        buf.writeln('   笔记：${b.note.trim()}');
      }
    }
    return buf.toString().trimRight();
  }
}
