import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Tổ chức Flygo v3 (`https://<tên>.organization.flygo.vn`): chỉ lưu host, trang trình khởi chạy của tổ chức mở trong
/// WebView (lib/v3/v3_org_page.dart). Lưu riêng ở v3orgs.json, không đụng danh sách máy chủ chat v2 (servers.json).
class V3Orgs {
  static List<String> hosts = [];

  /// Chế độ passkey của WebView: 'app' (WEB_AUTHENTICATION_SUPPORT_FOR_APP, cần host khai báo app trong
  /// /.well-known/assetlinks.json) hoặc 'browser' (FOR_BROWSER, thử nghiệm).
  static String webauthnMode = 'app';

  static bool _loaded = false;

  static Future<File> _file() async {
    final dir = await getApplicationSupportDirectory();
    await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}v3orgs.json');
  }

  static Future<void> load() async {
    if (_loaded) return;
    _loaded = true;
    try {
      final f = await _file();
      if (!await f.exists()) return;
      final j = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
      hosts = [for (final h in (j['hosts'] as List? ?? [])) if (h is String && h.isNotEmpty) h];
      webauthnMode = j['webauthn_mode'] == 'browser' ? 'browser' : 'app';
    } catch (_) {}
  }

  static Future<void> _save() async {
    final f = await _file();
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(jsonEncode({'hosts': hosts, 'webauthn_mode': webauthnMode}), flush: true);
    await tmp.rename(f.path);
  }

  /// Host tổ chức từ chữ người dùng nhập: `online`, `online.organization.flygo.vn`, `https://online.organization.flygo.vn/…`.
  /// Rỗng nếu không hợp lệ.
  static String normalize(String input) {
    var s = input.trim().toLowerCase();
    if (s.isEmpty) return '';
    if (!s.contains('://')) s = 'https://$s';
    final u = Uri.tryParse(s);
    var h = u?.host ?? '';
    if (h.isEmpty) return '';
    if (!h.contains('.')) h = '$h.organization.flygo.vn';
    return RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$').hasMatch(h) ? h : '';
  }

  static Future<void> add(String host) async {
    await load();
    hosts.remove(host);
    hosts.add(host);
    await _save();
  }

  static Future<void> remove(String host) async {
    await load();
    hosts.remove(host);
    await _save();
  }

  static Future<void> setWebauthnMode(String mode) async {
    webauthnMode = mode;
    await _save();
  }

  /// Tổ chức chứa [host]: chính host tổ chức hoặc host app / API của nó (`<app>.<tổ chức>`). Null nếu không thuộc
  /// tổ chức nào đã thêm.
  static String? orgOf(String host) {
    host = host.toLowerCase();
    for (final o in hosts) {
      if (host == o || host.endsWith('.$o')) return o;
    }
    return null;
  }

  static bool _orgLike(String host) => RegExp(r'^[a-z0-9-]+\.organization\.flygo\.vn$').hasMatch(host);

  /// Mã QR đăng nhập máy tính của tổ chức v3: `https://<tổ chức>/qr/<id>`. Nhận host đã thêm hoặc có dạng
  /// `<tên>.organization.flygo.vn`. Trả về địa chỉ cần mở, null nếu không phải.
  static Uri? qrTarget(String raw) {
    final u = Uri.tryParse(raw.trim());
    if (u == null || u.scheme != 'https' || u.pathSegments.length < 2 || u.pathSegments.first != 'qr') return null;
    final h = u.host.toLowerCase();
    return hosts.contains(h) || _orgLike(h) ? u : null;
  }
}
