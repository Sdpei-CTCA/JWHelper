import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/features/notice/data/notice_source.dart';
import 'package:JWHelper/features/notice/data/school_calendar_parser.dart';

void main() {
  final origin = Uri.parse(SchoolCalendarParser.origin);

  const validPngBase64 =
      'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYAAAAAYAAjCB0C8AAAAASUVORK5CYII=';

  group('校历列表解析', () {
    test('解析 cloudtopapi、static 外链与内联 base64 图片并保持服务端顺序', () {
      const rawJson = '''
{
  "code": "0x000000",
  "data": [
    {
      "content": "<p><img src=\\"https://cloudtopapi.sdpei.edu.cn/files/20260831/c84303f900d01cc488a4577d9847c500.png\\" alt=\\"\\" data-href=\\"\\" style=\\"\\"/></p>",
      "school": "山东体育学院",
      "title": "2026-2027 第二学期校历"
    },
    {
      "content": "<img src=\\"https://static.sdpei.edu.cn/app/schoolCalendar/17048531233871461108.png\\" alt=\\"上传成功！\\">",
      "school": "山东体育学院",
      "title": "2023-2024第二学期校历"
    },
    {
      "content": "<p><img src=\\"data:image/png;base64,$validPngBase64\\"/></p>",
      "school": "山东体育学院",
      "title": "2021-2022第二学期校历"
    }
  ]
}
''';

      final items = SchoolCalendarParser.parseListJson(
        jsonDecode(rawJson) as Map<String, dynamic>,
        origin,
      );

      expect(items.length, 3);
      expect(items[0].title, '2026-2027 第二学期校历');
      expect(items[0].school, '山东体育学院');
      expect(
        items[0].primaryImageSource,
        'https://cloudtopapi.sdpei.edu.cn/files/20260831/c84303f900d01cc488a4577d9847c500.png',
      );
      expect(items[1].title, '2023-2024第二学期校历');
      expect(
        items[1].primaryImageSource,
        'https://static.sdpei.edu.cn/app/schoolCalendar/17048531233871461108.png',
      );
      expect(items[2].title, '2021-2022第二学期校历');
      expect(
        SchoolCalendarParser.isDataImageUri(items[2].primaryImageSource),
        isTrue,
      );
      final decoded =
          SchoolCalendarParser.decodeDataImageUri(items[2].primaryImageSource);
      expect(decoded, isNotNull);
      expect(decoded!.length, greaterThan(10));
    });

    test('支持多图 HTML、相对路径、协议相对路径与去重，忽略空行', () {
      final items = SchoolCalendarParser.parseListJson({
        'code': '0x000000',
        'data': [
          {
            'title': '  ',
            'content': '',
          },
          {
            'title': '多图测试',
            'school': '山东体育学院',
            'content': '''
              <p><img src="/MergePortal/img/a.png"/></p>
              <p><img src="//static.sdpei.edu.cn/b.png"/></p>
              <p><img src="/MergePortal/img/a.png"/></p>
            ''',
          },
          {
            'title': '',
            'content': '<img src="cal.png"/>',
          },
        ],
      }, origin);

      expect(items.length, 2);
      expect(items[0].imageSources, [
        'https://pubfilestor.sdpei.edu.cn/MergePortal/img/a.png',
        'https://static.sdpei.edu.cn/b.png',
      ]);
      expect(items[1].title, '未命名校历');
      expect(
        items[1].primaryImageSource,
        'https://pubfilestor.sdpei.edu.cn/MergePortal/html/cal.png',
      );
    });

    test('无效 base64 或空数据 URI 安全返回 null', () {
      expect(SchoolCalendarParser.decodeDataImageUri('data:image/png;base64,'),
          isNull);
      expect(
        SchoolCalendarParser.decodeDataImageUri('data:image/png;base64,@@@'),
        isNull,
      );
      expect(
        SchoolCalendarParser.decodeDataImageUri('https://example.com/a.png'),
        isNull,
      );
    });

    test('认证错误码与业务错误码区分抛出 NoticeException', () {
      expect(
        () => SchoolCalendarParser.parseListJson(
          {'code': '0x010001', 'msg': '登录已过期'},
          origin,
        ),
        throwsA(
          isA<NoticeException>().having(
            (e) => e.kind,
            'kind',
            NoticeErrorKind.authFailed,
          ),
        ),
      );

      expect(
        () => SchoolCalendarParser.parseListJson(
          {'code': '0x999999', 'msg': '系统维护中'},
          origin,
        ),
        throwsA(
          isA<NoticeException>().having(
            (e) => e.kind,
            'kind',
            NoticeErrorKind.parse,
          ),
        ),
      );
    });
  });
}
