import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';

/// 图书馆请求失败原因分类，供界面给出对应的补救动作（绑定账号 / 重试 / 切 OPAC）。
enum LibraryErrorKind {
  /// 未绑定智慧山体账号，无法调用 `cplus.sdpei.edu.cn` 接口。
  notConfigured,

  /// 登录态已失效或认证失败。
  authFailed,

  /// 网络连接失败或超时。
  network,

  /// 非预期的 HTTP 状态码或跳转。
  http,

  /// 服务端返回体异常或业务码失败。
  parse,
}

class LibraryException implements Exception {
  const LibraryException(this.kind, this.message);

  final LibraryErrorKind kind;
  final String message;

  @override
  String toString() => message;
}

/// 图书馆原生数据接口（目前由 [CplusLibrarySource] 实现）。
abstract class LibrarySource {
  void updateCredentials({
    required String username,
    required String userToken,
    required String ctTicket,
    required String appCtTicket,
  });

  /// 获取热门搜索词（`rid=showHotSearch`）。
  Future<List<String>> fetchHotKeywords();

  /// 按关键词搜索图书（`rid=getBookInfoByInput`）。
  Future<List<LibraryBookSummary>> searchBooks({
    required String keyword,
    int type = 1,
    int page = 1,
    int pageCount = 15,
  });

  /// 获取书籍详情并客户端精准匹配目标书籍（`rid=showBookInfoByCallNo`）。
  Future<LibraryBookDetail> fetchBookDetail(LibraryBookSummary summary);

  /// 获取个人借阅统计（`rid=showMyBorrowInfo`）。
  Future<BorrowSummary> fetchBorrowSummary();

  /// 获取个人借阅列表（`rid=showMyBorrowList`，`state=0` 当前在借，`state=1` 历史借阅）。
  Future<({List<BorrowRecord> records, String serverDate})> fetchBorrowList({
    required int state,
    int page = 1,
    int pageCount = 15,
  });
}
