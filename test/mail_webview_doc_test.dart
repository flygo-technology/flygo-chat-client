// Trang HTML an toàn cho WebView thư (mailWebDocument): giữ thiết kế, bỏ script / on… / javascript:, ảnh đính kèm thành data:.
import 'package:flutter_test/flutter_test.dart';
import 'package:flygo_chat/ui/mail/mail_webview.dart';

void main() {
  test('bỏ phần nguy hiểm, giữ style, đổi ảnh đính kèm', () {
    final (page, quote) = mailWebDocument(
      '<html><head><style>.c{color:red}</style><script>alert(1)</script></head><body bgcolor="#eee">'
      '<div class="c" onclick="x()">Chào</div><a href="javascript:alert(2)">x</a><a href="https://a.b">ok</a>'
      '<img src="/mail/api/attachments/1/2"><img src="https://img/x.png"><iframe src="https://e"></iframe>'
      '<div class="gmail_quote">thư cũ</div></body></html>',
      images: {'/mail/api/attachments/1/2': 'data:image/png;base64,AAAA'},
    );
    expect(page, contains('.c{color:red}'));
    expect(page, isNot(contains('alert(1)')));
    expect(page, isNot(contains('onclick')));
    expect(page, isNot(contains('javascript:')));
    expect(page, isNot(contains('<iframe')));
    expect(page, contains('src="data:image/png;base64,AAAA"'));
    expect(page, contains('src="https://img/x.png"'));
    expect(page, contains("default-src 'none'"));
    expect(page, contains('bgcolor="#eee"'));
    expect(page, isNot(contains('thư cũ')));
    expect(quote, isTrue);
    expect(mailWebDocument('<div class="gmail_quote">thư cũ</div>', showQuote: true).$1, contains('thư cũ'));
  });
}
