import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/core/constants/campus_config.dart';
import 'package:JWHelper/features/library/data/library_parser.dart';
import 'package:JWHelper/features/library/data/library_source.dart';
import 'package:JWHelper/features/library/domain/borrow_record.dart';
import 'package:JWHelper/features/library/domain/library_book.dart';
import 'package:JWHelper/features/library/domain/opac_url_builder.dart';

void main() {
  group('LibraryParser.decodeResponseBody', () {
    test('strips leading newlines and whitespace before JSON', () {
      const raw = '\n\n\n\n                     \n'
          '{"code":"0x000000","msg":"成功","data":[]}';
      final decoded = LibraryParser.decodeResponseBody(raw);
      expect(decoded['code'], '0x000000');
      expect(decoded['data'], isEmpty);
    });

    test('detects auth failure from HTML login page or expired message', () {
      expect(
        () => LibraryParser.decodeResponseBody(
          '<html><script>location="https://sso.sdpei.edu.cn/login"</script></html>',
        ),
        throwsA(
          isA<LibraryException>()
              .having((e) => e.kind, 'kind', LibraryErrorKind.authFailed),
        ),
      );

      expect(
        () => LibraryParser.decodeResponseBody(
          '{"code":"0x000401","msg":"登录状态已过期，请重新登录"}',
        ),
        throwsA(
          isA<LibraryException>()
              .having((e) => e.kind, 'kind', LibraryErrorKind.authFailed),
        ),
      );
    });

    test('throws parse error with server message on non-success business code', () {
      expect(
        () => LibraryParser.decodeResponseBody(
          '{"code":"Util_class_0x00002960000","msg":"请求rid不存在"}',
        ),
        throwsA(
          isA<LibraryException>()
              .having((e) => e.kind, 'kind', LibraryErrorKind.parse)
              .having((e) => e.message, 'message', '请求rid不存在'),
        ),
      );
    });
  });

  group('LibraryParser hot keywords & search results', () {
    test('parses and deduplicates hot search keywords', () {
      final words = LibraryParser.parseHotKeywords({
        'code': '0x000000',
        'data': [
          {'TYPE': 1, 'WORDS': '健身'},
          {'TYPE': 1, 'WORDS': '材料力学'},
          {'TYPE': 1, 'WORDS': '健身'},
          {'TYPE': 1, 'WORDS': '  '},
        ],
      });
      expect(words, ['健身', '材料力学']);
    });

    test('parses search results with CLC category and campus hint', () {
      final results = LibraryParser.parseSearchResults({
        'code': '0x000000',
        'data': [
          {
            'M_TITLE': '健身科学(足球总动员)．(日照)',
            'M_PUBLISHER': '《健身科学》编辑部',
            'CALL_NO': 'G8',
            'OKNUM': 0,
            'M_AUTHOR': '刘禹含主编',
            'SUMNUM': 1,
          },
          {
            'M_TITLE': '哲学健身馆',
            'M_PUBLISHER': '重庆大学出版社',
            'CALL_NO': 'B-49',
            'OKNUM': 0,
            'M_AUTHOR': '(英)史蒂芬·劳(Stephen Law)著',
            'SUMNUM': 1,
          },
        ],
      });

      expect(results.length, 2);
      expect(results[0].campusHint, '日照');
      expect(results[0].clcCategory, '体育科学');
      expect(results[0].cleanTitle, '健身科学(足球总动员)');
      expect(results[1].campusHint, isNull);
      expect(results[1].clcCategory, '哲学宗教');
    });
  });

  group('LibraryParser.parseBookDetail (fixes official wrong-book basic bug)', () {
    test('matches exact target book instead of basic[0] and separates related books', () {
      const target = LibraryBookSummary(
        title: '哲学健身馆',
        author: '(英)史蒂芬·劳(Stephen Law)著',
        publisher: '重庆大学出版社',
        callNo: 'B-49',
      );

      final response = {
        'code': '0x000000',
        'msg': '根据ID获取书籍详细信息成功',
        'basic': {
          // 官方 App 后端硬取了 data[0]，实际是另一本书
          'M_TITLE': '科学世界观方法论',
          'M_ISBN': '9787305000584',
          'LIB_STATE': {'41': '可借', '43': '阅览', '100': '不可借'},
        },
        'data': [
          {
            'M_TITLE': '科学世界观方法论',
            'M_AUTHOR': '陆剑杰主编',
            'M_PUBLISHER': '南京大学出版社',
            'M_ISBN': '9787305000584',
            'M_PUB_YEAR': '1987',
            'PRICE': r'$2.70',
            'PROP_NO': '17311',
            'CALL_NO': 'B-49',
            'IN_DATE': '2010-12-18',
          },
          {
            'M_TITLE': '哲学健身馆',
            'M_AUTHOR': '(英)史蒂芬·劳(Stephen Law)著',
            'M_PUBLISHER': '重庆大学出版社',
            'M_ISBN': '978-7-5624-6835-6',
            'M_PUB_YEAR': '2012',
            'PRICE': 'CNY28.00',
            'PROP_NO': '143235',
            'CALL_NO': 'B-49',
            'IN_DATE': '2013-10-22',
          },
          {
            'M_TITLE': '哲学的故事',
            'M_AUTHOR': '(英)安妮·鲁尼著',
            'M_PUBLISHER': '重庆大学出版社',
            'M_ISBN': '978-7-5689-1092-7',
            'M_PUB_YEAR': '2018',
            'PRICE': 'CNY79.00',
            'PROP_NO': '190509',
            'CALL_NO': 'B-49',
            'IN_DATE': '2019-05-14',
          },
          {
            'M_TITLE': '哲学的故事',
            'M_AUTHOR': '(英)安妮·鲁尼著',
            'M_PUBLISHER': '重庆大学出版社',
            'M_ISBN': '978-7-5689-1092-7',
            'M_PUB_YEAR': '2018',
            'PRICE': 'CNY79.00',
            'PROP_NO': '190510',
            'CALL_NO': 'B-49',
            'IN_DATE': '2019-05-15',
          },
        ],
      };

      final detail = LibraryParser.parseBookDetail(response, target);
      expect(detail.matchedCopies.length, 1);
      expect(detail.primaryCopy, isNotNull);
      expect(detail.primaryCopy!.title, '哲学健身馆');
      expect(detail.effectiveIsbn, '978-7-5624-6835-6');
      expect(detail.primaryCopy!.pubYear, '2012');
      expect(detail.primaryCopy!.price, 'CNY28.00');
      expect(detail.statusLabelFor('41'), '可借');
      // relatedBooks 去重后应为 2 本（不含目标书）
      expect(detail.relatedBooks.map((e) => e.title).toList(), [
        '科学世界观方法论',
        '哲学的故事',
      ]);
    });

    test('returns null primaryCopy when target book is absent instead of falling back to basic[0]', () {
      const target = LibraryBookSummary(
        title: '生物材料力学与仿生学',
        author: '冯西桥主编',
        publisher: '上海交通大学出版社',
        callNo: 'G804.6',
      );
      final response = {
        'code': '0x000000',
        'basic': {
          'M_TITLE': '运动生物力学研究方法',
          'M_ISBN': '9999999999',
        },
        'data': [
          {
            'M_TITLE': '运动生物力学研究方法',
            'M_AUTHOR': '中国运动生物力学学会',
            'M_PUBLISHER': '中国运动生物力学学会',
            'CALL_NO': 'G804.6',
          },
        ],
      };

      final detail = LibraryParser.parseBookDetail(response, target);
      expect(detail.matchedCopies, isEmpty);
      expect(detail.primaryCopy, isNull);
      expect(detail.effectiveIsbn, isEmpty);
      expect(detail.relatedBooks.length, 1);
    });
  });

  group('BorrowRecord & BorrowSummary', () {
    test('parses borrow summary and handles overdue money', () {
      final summary = LibraryParser.parseBorrowSummary({
        'code': '0x000000',
        'nearToEnd': 1,
        'noReturn': 3,
        'overdue': 1,
        'overdueMoney': 2.5,
      });
      expect(summary.noReturn, 3);
      expect(summary.nearToEnd, 1);
      expect(summary.overdue, 1);
      expect(summary.overdueMoney, 2.5);
    });

    test('parses alternate field names defensively and computes daysRemaining', () {
      final record = BorrowRecord.fromJson({
        'BOOK_NAME': '运动生理学',
        'AUTHOR': '王瑞元',
        'BARCODE': 'BC12345',
        'LOCAL_NAME': '济南_书库',
        'LOAN_DATE': '2026-12-01',
        'SHOULD_RETURN_DATE': '2026-12-30',
      });

      expect(record.title, '运动生理学');
      expect(record.barCode, 'BC12345');
      expect(record.location, '济南_书库');
      expect(record.daysRemaining(DateTime(2026, 12, 26)), 4);
      expect(record.daysRemaining(DateTime(2027, 1, 2)), -3);
      expect(record.isReturned, isFalse);
    });
  });

  group('OpacUrlBuilder', () {
    test('prefers ISBN when valid', () {
      final uri = OpacUrlBuilder.buildBookHoldingUri(
        isbn: '978-7-5624-6835-6',
        title: '哲学健身馆',
      );
      final expectedOpac = Uri.parse(CampusConfig.opacBaseUrl);
      expect(uri.host, expectedOpac.host);
      expect(uri.port, expectedOpac.port);
      expect(uri.path, '/opac/search');
      expect(uri.queryParameters['searchWay'], 'isbn');
      expect(uri.queryParameters['q'], '978-7-5624-6835-6');
      expect(uri.queryParameters['searchSource'], 'reader');
    });

    test('falls back to cleaned title when ISBN is missing', () {
      final uri = OpacUrlBuilder.buildBookHoldingUri(
        isbn: '',
        title: '健身科学(足球总动员)．(日照)',
      );
      expect(uri.queryParameters['searchWay'], 'title');
      expect(uri.queryParameters['q'], '健身科学(足球总动员)');
    });
  });
}
