// Thư có màu (DHL, ngân hàng…): giữ màu chữ / <font color> / màu nền; màu quá gần nền giao diện thì chỉnh cho đọc được (Sếp 30/11).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flygo_chat/ui/mail/html_view.dart';

void main() {
  test('mailCssColor đọc #rgb, #rrggbb, rgb(), tên màu', () {
    expect(mailCssColor('#C00000'), const Color(0xFFC00000));
    expect(mailCssColor('#f00'), const Color(0xFFFF0000));
    expect(mailCssColor('rgb(255, 204, 0)'), const Color(0xFFFFCC00));
    expect(mailCssColor('Red'), const Color(0xFFFF0000));
    expect(mailCssColor('inherit'), isNull);
    expect(mailCssColor('windowtext'), isNull);
  });

  test('mailReadable: đủ tương phản thì giữ, thiếu thì chỉnh', () {
    expect(mailReadable(const Color(0xFFC00000), Colors.white), const Color(0xFFC00000));
    final fixed = mailReadable(const Color(0xFF000080), const Color(0xFF121212));
    expect(fixed.computeLuminance(), greaterThan(const Color(0xFF000080).computeLuminance()));
  });

  TextStyle? styleOf(WidgetTester t, String text) {
    for (final w in t.widgetList<RichText>(find.byType(RichText))) {
      TextStyle? found;
      void walk(InlineSpan s, TextStyle? inherited) {
        if (s is! TextSpan) return;
        final st = inherited?.merge(s.style) ?? s.style;
        if ((s.text ?? '').contains(text)) found ??= st;
        for (final c in s.children ?? const <InlineSpan>[]) { walk(c, st); }
      }
      walk(w.text, null);
      if (found != null) return found;
    }
    return null;
  }

  testWidgets('span style color, font color, nền màu', (t) async {
    await t.pumpWidget(const MaterialApp(home: Scaffold(body: MailHtml(
      '<p>Thường <span style="color:#C00000">ĐỎ</span> <font color="#008000">XANH</font> <span style="background-color:#FFFF00">NỀN</span></p>'))));
    await t.pump();
    expect(styleOf(t, 'ĐỎ')?.color, const Color(0xFFC00000));
    expect(styleOf(t, 'XANH')?.color, const Color(0xFF008000));
    expect(styleOf(t, 'NỀN')?.backgroundColor, const Color(0xFFFFFF00));
  });
}
