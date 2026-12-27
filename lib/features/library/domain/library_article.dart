import 'package:JWHelper/core/constants/campus_config.dart';

/// 图书馆官网资讯栏目。
enum LibraryArticleCategory {
  news(
    label: '馆务动态',
    listPath: '/934/list.htm',
  ),
  service(
    label: '读者服务',
    listPath: '/935/list.htm',
  );

  const LibraryArticleCategory({
    required this.label,
    required this.listPath,
  });

  final String label;
  final String listPath;

  String get listUrl => '${CampusConfig.tsgPortalUrl}$listPath';
}

/// 图书馆官网列表条目（馆务动态 / 读者服务）。
class LibraryArticle {
  const LibraryArticle({
    required this.id,
    required this.title,
    required this.url,
    required this.category,
    this.dateText = '',
    this.isNew = false,
  });

  final String id;
  final String title;
  final String url;
  final LibraryArticleCategory category;
  final String dateText;
  final bool isNew;

  LibraryArticle copyWith({
    String? id,
    String? title,
    String? url,
    LibraryArticleCategory? category,
    String? dateText,
    bool? isNew,
  }) {
    return LibraryArticle(
      id: id ?? this.id,
      title: title ?? this.title,
      url: url ?? this.url,
      category: category ?? this.category,
      dateText: dateText ?? this.dateText,
      isNew: isNew ?? this.isNew,
    );
  }

  factory LibraryArticle.fromJson(
    Map<String, dynamic> json, {
    required LibraryArticleCategory fallbackCategory,
  }) {
    final categoryName = json['category']?.toString();
    final category = LibraryArticleCategory.values.firstWhere(
      (c) => c.name == categoryName,
      orElse: () => fallbackCategory,
    );
    return LibraryArticle(
      id: (json['id'] ?? '').toString().trim(),
      title: (json['title'] ?? '').toString().trim(),
      url: (json['url'] ?? '').toString().trim(),
      category: category,
      dateText: (json['dateText'] ?? '').toString().trim(),
      isNew: json['isNew'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'url': url,
        'category': category.name,
        'dateText': dateText,
        'isNew': isNew,
      };
}

/// 官网文章附件。
class LibraryArticleAttachment {
  const LibraryArticleAttachment({
    required this.name,
    required this.url,
  });

  final String name;
  final String url;
}

/// 官网文章正文有序内容块类型。
enum LibraryArticleBlockType {
  text,
  heading,
  image,
}

/// 官网文章正文有序内容块（按原网页 DOM 顺序保留图文穿插关系）。
class LibraryArticleBlock {
  const LibraryArticleBlock.text(String this.text)
      : type = LibraryArticleBlockType.text,
        imageUrl = null,
        imageWidth = null,
        imageHeight = null;

  const LibraryArticleBlock.heading(String this.text)
      : type = LibraryArticleBlockType.heading,
        imageUrl = null,
        imageWidth = null,
        imageHeight = null;

  const LibraryArticleBlock.image(
    String this.imageUrl, {
    this.imageWidth,
    this.imageHeight,
  })  : type = LibraryArticleBlockType.image,
        text = null;

  final LibraryArticleBlockType type;
  final String? text;
  final String? imageUrl;
  final double? imageWidth;
  final double? imageHeight;
}

/// 官网文章原生阅读详情。
class LibraryArticleDetail {
  const LibraryArticleDetail({
    required this.title,
    this.publishTime = '',
    this.blocks = const [],
    this.paragraphs = const [],
    this.imageUrls = const [],
    this.attachments = const [],
    required this.sourceUrl,
  });

  final String title;
  final String publishTime;
  final List<LibraryArticleBlock> blocks;
  final List<String> paragraphs;
  final List<String> imageUrls;
  final List<LibraryArticleAttachment> attachments;
  final String sourceUrl;

  List<LibraryArticleBlock> get effectiveBlocks {
    if (blocks.isNotEmpty) return blocks;
    return [
      for (final p in paragraphs) LibraryArticleBlock.text(p),
      for (final url in imageUrls) LibraryArticleBlock.image(url),
    ];
  }
}
