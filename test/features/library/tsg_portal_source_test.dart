import 'package:flutter_test/flutter_test.dart';
import 'package:JWHelper/features/library/data/tsg_portal_source.dart';
import 'package:JWHelper/features/library/domain/library_article.dart';

void main() {
  group('HttpTsgPortalSource.parseArticleListHtml', () {
    test('extracts articles, normalizes HTTPS links, decodes entities, and derives dates from URL', () {
      final origin = HttpTsgPortalSource.origin;
      final httpOrigin = origin.replaceFirst('https://', 'http://');
      final sampleHtml = '''
<html><body>
  <div class="view" frag="窗口3" portletmode="simpleList">
    <ul class="info-list">
      <li><a href="/2026/1217/c934a101631/page.htm" target="_blank">山东体育学院|关于2026-2027学年第二学期本科教材征订的通知</a> <span></span></li>
      <li><a href="$httpOrigin/2026/1022/c935a86521/page.htm" target="_blank">&quot;体育书香&quot;读书月活动</a> <span>2026-10-25</span></li>
      <li><a href="/2026/1217/c934a101631/page.htm" target="_blank">重复链接应去重</a> <span></span></li>
    </ul>
  </div>
</body></html>
''';

      final news = HttpTsgPortalSource.parseArticleListHtml(
        sampleHtml,
        LibraryArticleCategory.news,
      );
      expect(news.length, 2);
      expect(news[0].id, 'news_c934a101631');
      expect(news[0].url, '$origin/2026/1217/c934a101631/page.htm');
      expect(news[0].dateText, '2026-12-17');

      expect(news[1].id, 'news_c935a86521');
      expect(news[1].title, '"体育书香"读书月活动');
      expect(news[1].url, '$origin/2026/1022/c935a86521/page.htm');
      expect(news[1].dateText, '2026-10-25');
    });
  });

  group('HttpTsgPortalSource.parseArticleDetailHtml', () {
    test('extracts title, publishTime, paragraphs, HTTPS images, and attachments', () {
      const html = '''
<html><head><title>文章页</title></head><body>
  <div id="body">
    <div class="view">
      <span class="view-title"><h2>本科教材征订的通知</h2></span>
      <span>发布时间：2026-12-17 14:09&nbsp;&nbsp;阅览次数：10</span>
      <div id="contentbody">
        <div class="wp_articlecontent">
          <p>第一段通知正文内容。</p>
          <p>__________</p>
          <p>第二段通知正文内容。</p>
          <p><img src="/_upload/article/images/demo.jpg" /></p>
          <p><a href="http://tsg.sdpei.edu.cn/_upload/article/files/booklist.xlsx">教材征订汇总表.xlsx</a></p>
        </div>
      </div>
    </div>
  </div>
</body></html>
''';

      final detail = HttpTsgPortalSource.parseArticleDetailHtml(
        html,
        Uri.parse('https://tsg.sdpei.edu.cn/2026/1217/c934a101631/page.htm'),
      );

      expect(detail.title, '本科教材征订的通知');
      expect(detail.publishTime, '2026-12-17 14:09');
      expect(detail.paragraphs, contains('第一段通知正文内容。'));
      expect(detail.paragraphs, contains('第二段通知正文内容。'));
      expect(detail.imageUrls, ['https://tsg.sdpei.edu.cn/_upload/article/images/demo.jpg']);
      expect(detail.attachments.length, 1);
      expect(detail.attachments.first.name, '教材征订汇总表.xlsx');
      expect(detail.attachments.first.url,
          'https://tsg.sdpei.edu.cn/_upload/article/files/booklist.xlsx');
    });

    test('preserves exact DOM order of interleaved text, headings, and inline images', () {
      const html = '''
<html><body>
  <div class="view">
    <span class="view-title"><h2>十月好书推荐</h2></span>
    <div class="wp_articlecontent">
      <p><style>p{margin:0;}</style><script>var a=1;</script>开篇导语。</p>
      <h2>《抗战家书》</h2>
      <p><img src="/_upload/article/images/book1.png" width="227" height="302" /></p>
      <p>前文介绍<img src="http://tsg.sdpei.edu.cn/_upload/article/images/inline.jpg" style="width: 480px; height: 240px;" />后文补充。</p>
      <p><img src="/_visitcount?siteId=19&amp;articleId=1" width="0" height="0" style="display:none" /></p>
      <p><img src="/_upload/article/images/hidden.png" style="display: none" /></p>
      <p>结语信息。</p>
    </div>
  </div>
</body></html>
''';

      final detail = HttpTsgPortalSource.parseArticleDetailHtml(
        html,
        Uri.parse('https://tsg.sdpei.edu.cn/2026/1022/c935a86521/page.htm'),
      );

      expect(detail.blocks.length, 7);
      expect(detail.blocks[0].type, LibraryArticleBlockType.text);
      expect(detail.blocks[0].text, '开篇导语。');
      expect(detail.blocks[0].text, isNot(contains('margin:0')));
      expect(detail.blocks[0].text, isNot(contains('var a=1')));

      expect(detail.blocks[1].type, LibraryArticleBlockType.heading);
      expect(detail.blocks[1].text, '《抗战家书》');

      expect(detail.blocks[2].type, LibraryArticleBlockType.image);
      expect(
        detail.blocks[2].imageUrl,
        'https://tsg.sdpei.edu.cn/_upload/article/images/book1.png',
      );
      expect(detail.blocks[2].imageWidth, 227);
      expect(detail.blocks[2].imageHeight, 302);

      expect(detail.blocks[3].type, LibraryArticleBlockType.text);
      expect(detail.blocks[3].text, '前文介绍');

      expect(detail.blocks[4].type, LibraryArticleBlockType.image);
      expect(
        detail.blocks[4].imageUrl,
        'https://tsg.sdpei.edu.cn/_upload/article/images/inline.jpg',
      );
      expect(detail.blocks[4].imageWidth, 480);
      expect(detail.blocks[4].imageHeight, 240);

      expect(detail.blocks[5].type, LibraryArticleBlockType.text);
      expect(detail.blocks[5].text, '后文补充。');

      expect(detail.blocks[6].type, LibraryArticleBlockType.text);
      expect(detail.blocks[6].text, '结语信息。');

      expect(detail.imageUrls, [
        'https://tsg.sdpei.edu.cn/_upload/article/images/book1.png',
        'https://tsg.sdpei.edu.cn/_upload/article/images/inline.jpg',
      ]);
      expect(detail.paragraphs, ['开篇导语。', '《抗战家书》', '前文介绍', '后文补充。', '结语信息。']);
    });
  });
}
