package vn.flygo.chat

import android.content.Context
import androidx.webkit.WebSettingsCompat
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/// Kênh "flygo/webauthn": bật passkey (WebAuthn) cho WebView của trang tổ chức v3 (Dart: lib/v3/v3_org_page.dart).
/// - status: WebView của máy có tính năng WEB_AUTHENTICATION không + phiên bản WebView.
/// - enable {id, mode}: đặt WebAuthn cho WebView có mã `id` (AndroidWebViewController.webViewIdentifier), phải gọi
///   trước khi tải trang. mode "app" = FOR_APP (origin phải khai báo app trong /.well-known/assetlinks.json),
///   "browser" = FOR_BROWSER (app tự nhận là trình duyệt, Credential Manager có thể từ chối app không phải trình duyệt).
class V3WebAuthn(private val context: Context, private val engine: FlutterEngine) {
    init {
        MethodChannel(engine.dartExecutor.binaryMessenger, "flygo/webauthn").setMethodCallHandler { call, result ->
            when (call.method) {
                "status" -> {
                    result.success(mapOf("supported" to supported(), "webview" to webviewVersion()))
                }
                "enable" -> {
                    val id = (call.argument<Number>("id") ?: return@setMethodCallHandler result.success(false)).toLong()
                    @Suppress("DEPRECATION")
                    val wv = WebViewFlutterAndroidExternalApi.getWebView(engine, id)
                    if (wv == null || !supported()) return@setMethodCallHandler result.success(false)
                    val mode = if (call.argument<String>("mode") == "browser") WebSettingsCompat.WEB_AUTHENTICATION_SUPPORT_FOR_BROWSER
                        else WebSettingsCompat.WEB_AUTHENTICATION_SUPPORT_FOR_APP
                    try {
                        WebSettingsCompat.setWebAuthenticationSupport(wv.settings, mode)
                        result.success(WebSettingsCompat.getWebAuthenticationSupport(wv.settings) == mode)
                    } catch (e: Exception) {
                        result.success(false)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun supported() = try { WebViewFeature.isFeatureSupported(WebViewFeature.WEB_AUTHENTICATION) } catch (e: Exception) { false }

    private fun webviewVersion(): String = try {
        WebViewCompat.getCurrentWebViewPackage(context)?.let { "${it.packageName} ${it.versionName}" } ?: ""
    } catch (e: Exception) { "" }
}
