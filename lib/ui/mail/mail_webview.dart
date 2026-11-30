// Thư HTML hiện bằng trình duyệt nhúng như Gmail (Sếp 30/11: thư Google Play bên Gmail đẹp, bên Flygo Chat xấu; "luôn hiện ảnh").
//   - Giữ nguyên thiết kế của thư: <style>, bảng, căn giữa, nền, phông, ảnh (ảnh mạng luôn hiện; ảnh đính kèm cid đổi thành data:).
//   - Khoá an toàn: bỏ <script>/<iframe>/<object>/<embed>, thuộc tính on…, link javascript:; CSP chặn script, kết nối, khung, form.
//   - Bấm link: không mở trong khung, chuyển cho app (onLink -> trình duyệt ngoài / thư mới).
//   - Khung cao đúng bằng nội dung (đo lại khi ảnh tải xong), không tự cuộn; lăn chuột trên thư thì cuộn danh sách bên ngoài.
//   - Nền trắng như Gmail kể cả giao diện tối (thư thiết kế cho nền trắng).
//   - Nền tảng không có WebView (Windows / Linux / web): dùng MailHtml cũ.
import 'dart:async';
import 'dart:convert';
import 'dart:io' show File, FileMode, Platform;

import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:html/dom.dart' as dom;
import 'package:html/parser.dart' as hp;
import 'package:webview_flutter/webview_flutter.dart';

import '../links.dart' show openInSystem;
import 'html_view.dart';

const _csp = "default-src 'none'; img-src * data: blob:; style-src 'unsafe-inline' *; font-src * data:; media-src * data:; "
    "form-action 'none'; frame-src 'none'; base-uri 'none'";

/// Trang HTML an toàn để nạp vào WebView. [images]: src ảnh đính kèm (/mail/api/attachments/…) -> data: URI.
/// Trả (trang, có phần trích dẫn không). [showQuote] = false: bỏ phần thư cũ được trích (như Gmail "…").
(String, bool) mailWebDocument(String html, {Map<String, String> images = const {}, bool showQuote = false}) {
  final doc = hp.parse(html);
  doc.querySelectorAll('script,noscript,iframe,frame,frameset,object,embed,applet,base,meta,link,title').forEach((e) => e.remove());
  for (final e in doc.querySelectorAll('*')) {
    for (final k in e.attributes.keys.toList()) {
      final name = k.toString().toLowerCase();
      final v = e.attributes[k] ?? '';
      if (name.startsWith('on')) e.attributes.remove(k);
      if ((name == 'href' || name == 'src' || name == 'action' || name == 'background' || name == 'xlink:href') && v.trim().toLowerCase().startsWith('javascript:')) e.attributes.remove(k);
    }
    if (e.localName == 'img') {
      final src = e.attributes['src'] ?? '';
      final d = images[src];
      if (d != null) e.attributes['src'] = d;
    }
    if (e.localName == 'a') e.attributes['target'] = '_blank';
  }
  final body = doc.body ?? doc.documentElement!;
  final quotes = body.querySelectorAll('*').where(isMailQuote).toList();
  if (!showQuote) {
    for (final q in quotes) {
      q.remove();
    }
  }
  final styles = (doc.head?.querySelectorAll('style') ?? const <dom.Element>[]).map((e) => e.outerHtml).join('\n');
  final bodyAttrs = body.attributes.entries.where((a) => ['style', 'bgcolor', 'class', 'text', 'link'].contains(a.key.toString().toLowerCase())).map((a) => ' ${a.key}="${const HtmlEscape(HtmlEscapeMode.attribute).convert(a.value)}"').join();
  final page = '<!doctype html><html><head><meta charset="utf-8">'
      '<meta http-equiv="Content-Security-Policy" content="$_csp">'
      '<meta name="viewport" content="width=device-width, initial-scale=1">'
      '<meta name="color-scheme" content="light only">'
      '<style>html,body{margin:0;padding:0;background:#fff;color:#202124;overflow:hidden;-webkit-text-size-adjust:100%}'
      'body{font:14.5px/1.5 -apple-system,BlinkMacSystemFont,"Segoe UI",Roboto,Arial,sans-serif;word-wrap:break-word;overflow-wrap:anywhere}'
      '#flygo-mail{padding:4px 2px;overflow-x:auto;overflow-y:hidden}img{max-width:100%;height:auto}pre{white-space:pre-wrap}</style>'
      '$styles</head><body$bodyAttrs><div id="flygo-mail">${body.innerHtml}</div></body></html>';
  return (page, quotes.isNotEmpty);
}

/// Có WebView cho thư trên nền tảng này không.
bool get mailWebViewSupported => !kIsWeb && !Platform.environment.containsKey('FLUTTER_TEST') && (Platform.isMacOS || Platform.isIOS || Platform.isAndroid);

class MailWebView extends StatefulWidget {
  const MailWebView(this.html, {super.key, this.onLink, this.inlineImage, this.fallback});
  final String html;
  final void Function(Uri uri)? onLink;
  final Future<Uint8List?> Function(String path)? inlineImage;

  /// Hiện khi WebView lỗi (vd. nền tảng thiếu WebView).
  final Widget? fallback;

  @override
  State<MailWebView> createState() => _MailWebViewState();
}

class _MailWebViewState extends State<MailWebView> {
  WebViewController? _web;
  double _height = 80;
  bool _hasQuote = false, _showQuote = false, _failed = false, _loaded = false;
  Map<String, String> _images = const {};
  final _timers = <Timer>[];

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(MailWebView old) {
    super.didUpdateWidget(old);
    if (old.html != widget.html) _start();
  }

  @override
  void dispose() {
    for (final t in _timers) {
      t.cancel();
    }
    super.dispose();
  }

  Future<void> _start() async {
    // Ảnh đính kèm trong thư (cid): cần đăng nhập để tải, nên tải trước rồi nhúng data:.
    final srcs = <String>{};
    for (final e in hp.parse(widget.html).querySelectorAll('img')) {
      final s = e.attributes['src'] ?? '';
      if (s.startsWith('/mail/api/attachments/')) srcs.add(s);
    }
    final images = <String, String>{};
    if (widget.inlineImage != null) {
      await Future.wait(srcs.map((s) async {
        final b = await widget.inlineImage!(s).catchError((_) => null);
        if (b != null && b.isNotEmpty) images[s] = 'data:${_mime(b)};base64,${base64Encode(b)}';
      }));
    }
    if (!mounted) return;
    _images = images;
    try {
      final web = _web ??= WebViewController()
        ..setJavaScriptMode(JavaScriptMode.unrestricted) // chỉ cho lệnh đo / cuộn của app (CSP chặn script của thư)
        ..addJavaScriptChannel('FlygoMail', onMessageReceived: _onMessage)
        ..setNavigationDelegate(NavigationDelegate(
          onNavigationRequest: (r) {
            final u = r.url;
            if (u.startsWith('about:') || u.startsWith('data:')) return NavigationDecision.navigate;
            final uri = mailLinkUri(u);
            if (uri != null) widget.onLink != null ? widget.onLink!(uri) : openInSystem(uri);
            return NavigationDecision.prevent;
          },
          onPageFinished: (_) => _afterLoad(),
          // Không chuyển về cách vẽ cũ vì lỗi tài nguyên: WKWebView báo cả lần nạp bị huỷ (-999) / ảnh lỗi như lỗi khung chính.
          onWebResourceError: (e) => _diag('resource ${e.errorCode} ${e.errorType} main=${e.isForMainFrame} ${e.description}'),
        ));
      // macOS: setBackgroundColor ném UnimplementedError (setOpaque) -> trước đây làm khung thư rơi về cách vẽ cũ. Nền trắng đã có từ CSS.
      if (!Platform.isMacOS) await web.setBackgroundColor(Colors.white).catchError((_) {});
      await _load(web);
    } catch (e, st) {
      _diag('start $e\n$st');
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _load(WebViewController web) async {
    final (page, hasQuote) = mailWebDocument(widget.html, images: _images, showQuote: _showQuote);
    _hasQuote = hasQuote;
    _loaded = false;
    await web.loadHtmlString(page);
    if (mounted) setState(() {});
  }

  void _afterLoad() {
    _loaded = true;
    // Lăn chuột trên thư: chuyển cho danh sách bên ngoài (khung không tự cuộn); đo chiều cao khi ảnh / phông tải xong.
    _web?.runJavaScript('''
      (function(){
        if (window.__flygo) return; window.__flygo = 1;
        var h = function(){ try { FlygoMail.postMessage(JSON.stringify({h: Math.ceil(document.getElementById('flygo-mail').getBoundingClientRect().height) + 8})); } catch(e){} };
        var box = document.getElementById('flygo-mail');
        window.addEventListener('wheel', function(e){
          if (Math.abs(e.deltaY) > Math.abs(e.deltaX)) { e.preventDefault(); FlygoMail.postMessage(JSON.stringify({dy: e.deltaY})); return; }
          // vuốt ngang: thư rộng hơn khung thì cuộn ngang trong thư; còn lại là cử chỉ quay lại
          var atLeft = box.scrollLeft <= 0, wide = box.scrollWidth > box.clientWidth + 2;
          if (!wide || (atLeft && e.deltaX < 0)) { e.preventDefault(); FlygoMail.postMessage(JSON.stringify({dx: e.deltaX})); }
        }, {passive:false});
        window.addEventListener('mouseup', function(e){ if (e.button === 3) { e.preventDefault(); FlygoMail.postMessage('{"back":1}'); } });
        Array.prototype.forEach.call(document.images, function(i){ if (!i.complete) i.addEventListener('load', h); });
        if (window.ResizeObserver) new ResizeObserver(h).observe(document.getElementById('flygo-mail'));
        h();
      })();
    ''').catchError((_) {});
    for (final ms in [300, 1200, 3000]) {
      _timers.add(Timer(Duration(milliseconds: ms), _measure));
    }
  }

  Future<void> _measure() async {
    final r = await _web?.runJavaScriptReturningResult("Math.ceil(document.getElementById('flygo-mail').getBoundingClientRect().height) + 8").catchError((_) => 0);
    final h = double.tryParse('$r');
    if (h != null && h > 0 && mounted && (h - _height).abs() > 1) setState(() => _height = h);
  }

  void _onMessage(JavaScriptMessage m) {
    final j = jsonDecode(m.message);
    if (j is! Map) return;
    if (j['h'] is num) {
      final h = (j['h'] as num).toDouble();
      if (h > 0 && mounted && (h - _height).abs() > 1) setState(() => _height = h);
    }
    if (j['dx'] is num) context.findAncestorStateOfType<_MailBackGestureState>()?._feed((j['dx'] as num).toDouble(), 0);
    if (j['back'] != null) context.findAncestorStateOfType<_MailBackGestureState>()?.widget.onBack();
    if (j['dy'] is num) {
      final pos = Scrollable.maybeOf(context)?.position;
      if (pos != null) pos.jumpTo((pos.pixels + (j['dy'] as num).toDouble()).clamp(pos.minScrollExtent, pos.maxScrollExtent));
    }
  }

  /// Ghi lỗi WebView thư vào ~/Library/Logs/flygo-mail-webview.log (bản release không có console) để chẩn đoán.
  static void _diag(String s) {
    try {
      final home = Platform.environment['HOME'];
      if (home == null) return;
      File('$home/Library/Logs/flygo-mail-webview.log').writeAsStringSync('${DateTime.now().toIso8601String()} $s\n', mode: FileMode.append);
    } catch (_) {}
  }

  static String _mime(Uint8List b) {
    if (b.length > 3 && b[0] == 0x89 && b[1] == 0x50) return 'image/png';
    if (b.length > 2 && b[0] == 0xFF && b[1] == 0xD8) return 'image/jpeg';
    if (b.length > 3 && b[0] == 0x47 && b[1] == 0x49) return 'image/gif';
    if (b.length > 11 && b[8] == 0x57 && b[9] == 0x45) return 'image/webp';
    return 'image/png';
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) return widget.fallback ?? MailHtml(widget.html, onLink: widget.onLink, inlineImage: widget.inlineImage, loadImages: true);
    final web = _web;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: Container(
          color: Colors.white,
          height: _height,
          child: web == null ? const SizedBox() : AnimatedOpacity(opacity: _loaded ? 1 : 0, duration: const Duration(milliseconds: 150), child: WebViewWidget(controller: web)),
        ),
      ),
      if (_hasQuote)
        Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Tooltip(
            message: _showQuote ? 'Ẩn nội dung đã cắt bớt' : 'Hiện nội dung đã cắt bớt',
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () {
                setState(() => _showQuote = !_showQuote);
                if (_web != null) _load(_web!);
              },
              child: Padding(padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2), child: Icon(Icons.more_horiz, color: Theme.of(context).hintColor)),
            ),
          ),
        ),
    ]);
  }
}


/// Quay lại danh sách thư bằng nút Back của chuột hoặc vuốt ngang (Magic Mouse / trackpad, vuốt sang phải), kể cả khi con trỏ
/// đang trên nội dung thư (WebView chuyển cử chỉ ra đây). Sếp 30/11: "vuốt imouse để back trên email nó không hoạt động".
class MailBackGesture extends StatefulWidget {
  const MailBackGesture({super.key, required this.onBack, required this.child});
  final VoidCallback onBack;
  final Widget child;

  @override
  State<MailBackGesture> createState() => _MailBackGestureState();
}

class _MailBackGestureState extends State<MailBackGesture> {
  double _acc = 0;
  DateTime _last = DateTime(0), _fired = DateTime(0);
  static const _threshold = 140.0;

  /// dx < 0: nội dung kéo sang phải (vuốt hai ngón từ trái sang phải) = quay lại.
  void _feed(double dx, double dy) {
    final now = DateTime.now();
    if (now.difference(_last).inMilliseconds > 350) _acc = 0;
    _last = now;
    if (dx.abs() < dy.abs() * 2) return;
    _acc += dx;
    if (_acc < -_threshold && now.difference(_fired).inMilliseconds > 800) {
      _fired = now;
      _acc = 0;
      widget.onBack();
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
        behavior: HitTestBehavior.translucent,
        onPointerDown: (e) { if (e.buttons & kBackMouseButton != 0) widget.onBack(); },
        onPointerSignal: (e) { if (e is PointerScrollEvent) _feed(e.scrollDelta.dx, e.scrollDelta.dy); },
        onPointerPanZoomUpdate: (e) => _feed(-e.panDelta.dx, -e.panDelta.dy),
        child: widget.child,
      );
}
