import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../i18n/i18n.dart';
import '../ui/app_route.dart';
import '../ui/mini_app_view.dart' show ScanOncePage;
import '../ui/theme.dart';
import 'v3_orgs.dart';

/// Kênh "flygo/webauthn" (MainActivity.kt): bật passkey (WebAuthn) cho WebView của trang tổ chức.
const _channel = MethodChannel('flygo/webauthn');

/// Trạng thái WebAuthn của Android System WebView trên máy: có hỗ trợ không + phiên bản WebView.
Future<({bool supported, String webview})> webauthnStatus() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return (supported: false, webview: '');
  try {
    final m = await _channel.invokeMapMethod<String, dynamic>('status');
    return (supported: m?['supported'] == true, webview: m?['webview'] as String? ?? '');
  } catch (_) {
    return (supported: false, webview: '');
  }
}

/// Mở bằng Chrome Custom Tab (passkey của Google Password Manager chạy chắc chắn ở đây).
Future<void> openInCustomTab(Uri u) => launchUrl(u, mode: LaunchMode.inAppBrowserView);

/// Thêm tổ chức v3: hỏi host, lưu, trả về host (null nếu huỷ).
Future<String?> addV3Org(BuildContext context) async {
  final ctl = TextEditingController();
  String? err;
  final host = await showDialog<String>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, setD) => AlertDialog(
        title: Text(tr('Thêm tổ chức v3')),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(
            controller: ctl,
            autofocus: true,
            keyboardType: TextInputType.url,
            autocorrect: false,
            decoration: InputDecoration(hintText: 'online.organization.flygo.vn', errorText: err),
            onSubmitted: (_) {
              final h = V3Orgs.normalize(ctl.text);
              h.isEmpty ? setD(() => err = tr('Địa chỉ tổ chức không hợp lệ')) : Navigator.pop(d, h);
            },
          ),
          const SizedBox(height: 8),
          Text(tr('Nhập địa chỉ tổ chức, hoặc chỉ tên (vd. online).'), style: TextStyle(fontSize: 12, color: Pal.of(d).sub)),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Hủy'))),
          FilledButton(
            onPressed: () {
              final h = V3Orgs.normalize(ctl.text);
              h.isEmpty ? setD(() => err = tr('Địa chỉ tổ chức không hợp lệ')) : Navigator.pop(d, h);
            },
            child: Text(tr('Thêm')),
          ),
        ],
      ),
    ),
  );
  if (host != null) await V3Orgs.add(host);
  return host;
}

/// Mở trang tổ chức v3 (trình khởi chạy `https://<host>/` hoặc [url] cụ thể, vd. mã QR `/qr/<id>`).
Future<void> openV3Org(BuildContext context, String host, {Uri? url}) =>
    Navigator.of(context).push(AppPageRoute(builder: (_) => V3OrgPage(host: host, url: url)));

/// Quét mã QR rồi mở trong tổ chức v3 (mã đăng nhập máy tính `https://<tổ chức>/qr/<id>`). Trả về true nếu đã mở.
Future<bool> scanV3Qr(BuildContext context) async {
  final raw = await Navigator.of(context).push<String>(MaterialPageRoute(builder: (_) => const ScanOncePage()));
  if (raw == null || !context.mounted) return false;
  return openV3Qr(context, raw, replace: false);
}

/// Nội dung mã QR là mã đăng nhập của tổ chức v3: thêm tổ chức (nếu chưa có) và mở trang đó. [replace]: thay trang
/// hiện tại (trang quét QR) bằng trang tổ chức.
Future<bool> openV3Qr(BuildContext context, String raw, {bool replace = true}) async {
  await V3Orgs.load();
  final u = V3Orgs.qrTarget(raw);
  if (u == null) {
    if (!replace && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr('Không phải mã QR đăng nhập của tổ chức v3'))));
    }
    return false;
  }
  if (!V3Orgs.hosts.contains(u.host)) await V3Orgs.add(u.host);
  if (!context.mounted) return false;
  final route = AppPageRoute(builder: (_) => V3OrgPage(host: u.host, url: u));
  replace ? await Navigator.of(context).pushReplacement(route) : await Navigator.of(context).push(route);
  return true;
}

/// Danh sách tổ chức v3 (màn đăng nhập: dùng được khi chưa đăng nhập máy chủ chat v2 nào).
class V3OrgsPage extends StatefulWidget {
  const V3OrgsPage({super.key});
  @override
  State<V3OrgsPage> createState() => _V3OrgsPageState();
}

class _V3OrgsPageState extends State<V3OrgsPage> {
  @override
  void initState() {
    super.initState();
    V3Orgs.load().then((_) => mounted ? setState(() {}) : null);
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Tổ chức v3')),
        actions: [
          IconButton(tooltip: tr('Quét mã QR'), icon: const Icon(Icons.qr_code_scanner_rounded), onPressed: () => scanV3Qr(context)),
        ],
      ),
      body: ListView(children: [
        for (final h in V3Orgs.hosts)
          ListTile(
            leading: Icon(Icons.apartment_rounded, color: pal.accentText),
            title: Text(h.split('.').first, style: TextStyle(color: pal.text, fontWeight: FontWeight.w500)),
            subtitle: Text(h, style: TextStyle(color: pal.sub)),
            trailing: IconButton(
              tooltip: tr('Bỏ tổ chức này'),
              icon: Icon(Icons.close, color: pal.sub),
              onPressed: () async {
                await V3Orgs.remove(h);
                setState(() {});
              },
            ),
            onTap: () => openV3Org(context, h),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Center(
            child: TextButton.icon(
              icon: Icon(Icons.add_circle_outline, color: pal.accentText),
              label: Text(tr('Thêm tổ chức v3'), style: TextStyle(color: pal.accentText, fontWeight: FontWeight.w600, fontSize: 15)),
              onPressed: () async {
                final h = await addV3Org(context);
                if (h == null || !context.mounted) return;
                setState(() {});
                openV3Org(context, h);
              },
            ),
          ),
        ),
      ]),
    );
  }
}

/// Trang của một tổ chức v3 trong WebView, có passkey (WebAuthn qua Credential Manager của Android).
/// Địa chỉ của tổ chức và app của nó (`*.<tổ chức>`) ở lại trong WebView; địa chỉ khác mở bằng app ngoài.
class V3OrgPage extends StatefulWidget {
  final String host;
  final Uri? url;
  const V3OrgPage({super.key, required this.host, this.url});
  @override
  State<V3OrgPage> createState() => _V3OrgPageState();
}

class _V3OrgPageState extends State<V3OrgPage> {
  late final WebViewController _ctl;
  bool _loading = true;
  int _progress = 0;
  String _title = '';
  Uri? _current;
  /// null = đang kiểm; false = WebView của máy không có passkey → gợi ý mở bằng Chrome.
  bool? _webauthn;
  String _webviewVersion = '';
  bool _hint = true;

  Uri get _start => widget.url ?? Uri.https(widget.host, '/');

  @override
  void initState() {
    super.initState();
    _ctl = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(NavigationDelegate(
        onNavigationRequest: _onNav,
        onProgress: (p) => mounted ? setState(() => _progress = p) : null,
        onPageStarted: (u) => mounted ? setState(() => _loading = true) : null,
        onPageFinished: (u) async {
          final t = await _ctl.getTitle();
          if (mounted) setState(() {
            _loading = false;
            _current = Uri.tryParse(u);
            _title = t ?? '';
          });
        },
      ));
    _init();
  }

  Future<void> _init() async {
    await V3Orgs.load();
    final st = await webauthnStatus();
    var on = false;
    final p = _ctl.platform;
    if (st.supported && p is AndroidWebViewController) {
      try {
        on = await _channel.invokeMethod<bool>('enable', {'id': p.webViewIdentifier, 'mode': V3Orgs.webauthnMode}) == true;
      } catch (_) {}
    }
    if (!mounted) return;
    setState(() {
      _webauthn = on;
      _webviewVersion = st.webview;
    });
    await _ctl.loadRequest(_start);
  }

  bool _inOrg(Uri u) {
    final h = u.host.toLowerCase();
    return h == widget.host || h.endsWith('.${widget.host}') || V3Orgs.orgOf(h) != null;
  }

  NavigationDecision _onNav(NavigationRequest r) {
    final u = Uri.tryParse(r.url);
    if (u == null) return NavigationDecision.prevent;
    if (const {'about', 'data', 'blob', 'javascript'}.contains(u.scheme)) return NavigationDecision.navigate;
    if ((u.scheme == 'https' || u.scheme == 'http') && _inOrg(u)) return NavigationDecision.navigate;
    // Ngoài tổ chức (trang khác, intent:, mailto:, tel:…): mở bằng app ngoài, WebView đứng yên.
    launchUrl(u, mode: LaunchMode.externalApplication).catchError((_) => false);
    return NavigationDecision.prevent;
  }

  Future<void> _menu(String v) async {
    final cur = _current ?? _start;
    switch (v) {
      case 'reload':
        await _ctl.reload();
      case 'home':
        await _ctl.loadRequest(Uri.https(widget.host, '/'));
      case 'tab':
        await openInCustomTab(cur);
      case 'copy':
        await Clipboard.setData(ClipboardData(text: cur.toString()));
      case 'mode':
        await V3Orgs.setWebauthnMode(V3Orgs.webauthnMode == 'app' ? 'browser' : 'app');
        if (!mounted) return;
        // Chế độ passkey chỉ đặt được trước khi tải trang: mở lại trang.
        Navigator.of(context).pushReplacement(AppPageRoute(builder: (_) => V3OrgPage(host: widget.host, url: cur)));
      case 'info':
        if (!mounted) return;
        showDialog<void>(
          context: context,
          builder: (d) => AlertDialog(
            title: Text(tr('Thông tin passkey')),
            content: SelectableText(
                'Host: ${widget.host}\nWebView: ${_webviewVersion.isEmpty ? '?' : _webviewVersion}\n'
                'WebAuthn: ${_webauthn == true ? 'ON (${V3Orgs.webauthnMode})' : 'OFF'}\nURL: $cur'),
            actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr('Đóng')))],
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final pal = Pal.of(context);
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _ctl.canGoBack()) {
          await _ctl.goBack();
        } else if (context.mounted) {
          Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_title.isEmpty ? widget.host.split('.').first : _title, style: const TextStyle(fontSize: 17)),
            Text((_current ?? _start).host, style: TextStyle(fontSize: 12, color: pal.sub)),
          ]),
          actions: [
            IconButton(tooltip: tr('Quét mã QR'), icon: const Icon(Icons.qr_code_scanner_rounded), onPressed: () => scanV3Qr(context)),
            PopupMenuButton<String>(
              onSelected: _menu,
              itemBuilder: (_) => [
                PopupMenuItem(value: 'home', child: Text(tr('Trang tổ chức'))),
                PopupMenuItem(value: 'reload', child: Text(tr('Tải lại'))),
                PopupMenuItem(value: 'tab', child: Text(tr('Mở bằng Chrome'))),
                PopupMenuItem(value: 'copy', child: Text(tr('Chép địa chỉ'))),
                PopupMenuItem(
                    value: 'mode',
                    child: Text(V3Orgs.webauthnMode == 'app' ? tr('Passkey: thử chế độ trình duyệt') : tr('Passkey: về chế độ ứng dụng'))),
                PopupMenuItem(value: 'info', child: Text(tr('Thông tin passkey'))),
              ],
            ),
          ],
          bottom: _loading
              ? PreferredSize(
                  preferredSize: const Size.fromHeight(2),
                  child: LinearProgressIndicator(value: _progress == 0 ? null : _progress / 100, minHeight: 2),
                )
              : null,
        ),
        body: Column(children: [
          if (_webauthn != null && _hint)
            MaterialBanner(
              backgroundColor: pal.surface,
              content: Text(
                _webauthn!
                    ? tr('Passkey trong app cần tổ chức khai báo app này. Nếu passkey không hiện, bấm ⋮ → Mở bằng Chrome.')
                    : tr('WebView của máy chưa hỗ trợ passkey (cần cập nhật Android System WebView). Bấm ⋮ → Mở bằng Chrome.'),
                style: TextStyle(fontSize: 13, color: pal.text),
              ),
              actions: [
                TextButton(onPressed: () => openInCustomTab(_current ?? _start), child: Text(tr('Mở bằng Chrome'))),
                TextButton(onPressed: () => setState(() => _hint = false), child: Text(tr('Ẩn'))),
              ],
            ),
          Expanded(child: _webauthn == null ? const SizedBox.shrink() : WebViewWidget(controller: _ctl)),
        ]),
      ),
    );
  }
}
