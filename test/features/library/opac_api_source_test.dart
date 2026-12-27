import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/features/library/data/opac_api_source.dart';
import 'package:JWHelper/features/library/domain/opac_book_enrichment.dart';
import 'package:JWHelper/features/library/domain/opac_url_builder.dart';

void main() {
  group('HttpOpacApiSource parsers', () {
    test('parseHoldingJson extracts full callNo, campus locations, and availability', () {
      final sampleJson = <String, dynamic>{
        'holdingList': [
          {
            'recno': 485823,
            'bookrecno': 143235,
            'state': 2,
            'barcode': '00346631',
            'callno': 'B-49/16',
            'curlib': 'sdty_lib',
            'curlocal': 'jinan_sk',
            'totalLoanNum': 3,
            'indate': '2013-10-22',
          },
          {
            'recno': 485824,
            'bookrecno': 143235,
            'state': 3,
            'barcode': '00346632',
            'callno': 'B-49/16',
            'curlib': 'sdty_lib',
            'curlocal': 'rizhao_sk',
            'totalLoanNum': 5,
            'indate': '2014-01-10',
          },
        ],
        'libcodeMap': {'sdty_lib': '山东体育学院图书馆'},
        'localMap': {
          'jinan_sk': '济南_书库',
          'rizhao_sk': '日照_书库',
        },
        'holdStateMap': {
          '2': {'stateType': 2, 'stateName': '在馆'},
          '3': {'stateType': 3, 'stateName': '借出'},
        },
      };

      final parsed = HttpOpacApiSource.parseHoldingJson(sampleJson, '143235');
      expect(parsed.fullCallNo, 'B-49/16');
      expect(parsed.holdings.length, 2);
      expect(parsed.holdings[0].curLocalName, '济南_书库');
      expect(parsed.holdings[0].campus, '济南');
      expect(parsed.holdings[0].isAvailable, isTrue);
      expect(parsed.holdings[1].curLocalName, '日照_书库');
      expect(parsed.holdings[1].campus, '日照');
      expect(parsed.holdings[1].isAvailable, isFalse);

      final enrichment = OpacBookEnrichment(
        bookrecno: '143235',
        fullCallNo: parsed.fullCallNo,
        holdings: parsed.holdings,
        fetchedAt: DateTime(2026, 12, 27),
      );
      expect(enrichment.availableCount, 1);
      expect(enrichment.totalCount, 2);
      expect(
        enrichment.formatLocationSummary(preferredCampus: '济南'),
        contains('济南_书库'),
      );
    });

    test('parseBiblioJson extracts summary, page, subject tags, and ISBN', () {
      final sampleJson = <String, dynamic>{
        'biblios': {
          'bookrecno': 143235,
          'title': '哲学健身馆',
          'author': '(英)史蒂芬·劳著',
          'publisher': '重庆大学出版社',
          'pubdate': '2012',
          'isbn': '978-7-5624-6835-6',
          'classNo': 'B-49',
          'page': '343页',
          'price': 'CNY28.00',
          'subject': '哲学; 思维训练',
          'summary': '本书相当于哲学思维训练课程的读本。',
        },
      };

      final biblio = HttpOpacApiSource.parseBiblioJson(sampleJson, '143235');
      expect(biblio, isNotNull);
      expect(biblio!.title, '哲学健身馆');
      expect(biblio.isbn, '978-7-5624-6835-6');
      expect(biblio.page, '343页');
      expect(biblio.summary, contains('哲学思维训练'));
      expect(biblio.subjectTags, ['哲学', '思维训练']);
    });

    test('parseLoanRankHtml parses bookLoanRank table rows', () {
      const html = '''
<html><body>
  <table>
    <tr>
      <td>序号</td><td>书名</td><td>作者</td><td>出版社</td><td>出版时间</td><td>借阅量</td>
    </tr>
    <tr>
      <td width="80">1</td>
      <td width="270"><a href="/opac/book/78242">平凡的世界．第一部</a></td>
      <td width="150">路遥著</td>
      <td width="180">北京十月文艺出版社</td>
      <td width="100">2009</td>
      <td width="80">201</td>
    </tr>
    <tr>
      <td width="80">2</td>
      <td width="270"><a href="/opac/book/10354">篮球规则(1990)</a></td>
      <td width="150">国家体委编</td>
      <td width="180">人民体育出版社</td>
      <td width="100">1992.10</td>
      <td width="80">155</td>
    </tr>
  </table>
</body></html>
''';

      final entries = HttpOpacApiSource.parseLoanRankHtml(html);
      expect(entries.length, 2);
      expect(entries[0].rank, 1);
      expect(entries[0].bookrecno, '78242');
      expect(entries[0].title, '平凡的世界．第一部');
      expect(entries[0].loanCount, 201);
      expect(entries[1].rank, 2);
      expect(entries[1].bookrecno, '10354');
      expect(entries[1].loanCount, 155);
    });

    test('OpacUrlBuilder.extractBookrecno extracts ID from OPAC book URLs', () {
      expect(
        OpacUrlBuilder.extractBookrecno(
          'https://lib.sdpei.edu.cn:8088/opac/book/201094',
        ),
        '201094',
      );
      expect(
        OpacUrlBuilder.extractBookrecno(
          'https://lib.sdpei.edu.cn:8088/opac/book/143235?foo=1',
        ),
        '143235',
      );
      expect(
        OpacUrlBuilder.extractBookrecno(
          'https://lib.sdpei.edu.cn:8088/opac/search?q=test',
        ),
        isNull,
      );
    });
  });
}
