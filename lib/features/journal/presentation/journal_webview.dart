import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:webview_all/webview_all.dart' as windows_webview;
import 'package:webview_flutter/webview_flutter.dart' as native_webview;

export 'package:webview_flutter/webview_flutter.dart'
    show
        JavaScriptMode,
        NavigationDecision,
        WebResourceError,
        WebResourceErrorType;

/// Keep the established platform WebView on Apple and Android. The Windows
/// controller uses WebView2, while the Journal speaks the same small API.
class WebViewController {
  WebViewController()
    : _native = Platform.isWindows ? null : native_webview.WebViewController(),
      _windows = Platform.isWindows
          ? windows_webview.WebViewController()
          : null;

  final native_webview.WebViewController? _native;
  final windows_webview.WebViewController? _windows;

  Future<void> setJavaScriptMode(native_webview.JavaScriptMode mode) =>
      _native?.setJavaScriptMode(mode) ??
      _windows!.setJavaScriptMode(
        mode == native_webview.JavaScriptMode.unrestricted
            ? windows_webview.JavaScriptMode.unrestricted
            : windows_webview.JavaScriptMode.disabled,
      );

  Future<void> setNavigationDelegate(NavigationDelegate delegate) {
    if (_native case final controller?) {
      return controller.setNavigationDelegate(
        native_webview.NavigationDelegate(
          onNavigationRequest: delegate.onNavigationRequest,
          onWebResourceError: delegate.onWebResourceError,
        ),
      );
    }
    return _windows!.setNavigationDelegate(
      windows_webview.NavigationDelegate(
        onNavigationRequest: (request) {
          final decision = delegate.onNavigationRequest?.call(
            native_webview.NavigationRequest(
              url: request.url,
              isMainFrame: request.isMainFrame,
            ),
          );
          return decision == native_webview.NavigationDecision.prevent
              ? windows_webview.NavigationDecision.prevent
              : windows_webview.NavigationDecision.navigate;
        },
        onWebResourceError: (error) => delegate.onWebResourceError?.call(
          native_webview.WebResourceError(
            errorCode: error.errorCode,
            description: error.description,
            isForMainFrame: error.isForMainFrame,
            url: error.url,
            errorType:
                error.errorType ==
                    windows_webview
                        .WebResourceErrorType
                        .webContentProcessTerminated
                ? native_webview
                      .WebResourceErrorType
                      .webContentProcessTerminated
                : native_webview.WebResourceErrorType.unknown,
          ),
        ),
      ),
    );
  }

  Future<void> addJavaScriptChannel(
    String name, {
    required void Function(native_webview.JavaScriptMessage) onMessageReceived,
  }) =>
      _native?.addJavaScriptChannel(
        name,
        onMessageReceived: onMessageReceived,
      ) ??
      _windows!.addJavaScriptChannel(
        name,
        onMessageReceived: (message) => onMessageReceived(
          native_webview.JavaScriptMessage(message: message.message),
        ),
      );

  Future<void> setOnJavaScriptTextInputDialog(
    Future<String> Function(native_webview.JavaScriptTextInputDialogRequest)
    onJavaScriptTextInputDialog,
  ) =>
      _native?.setOnJavaScriptTextInputDialog(onJavaScriptTextInputDialog) ??
      _windows!.setOnJavaScriptTextInputDialog(
        (request) => onJavaScriptTextInputDialog(
          native_webview.JavaScriptTextInputDialogRequest(
            message: request.message,
            url: request.url,
            defaultText: request.defaultText,
          ),
        ),
      );

  Future<void> loadHtmlString(String html, {String? baseUrl}) =>
      _native?.loadHtmlString(html, baseUrl: baseUrl) ??
      _windows!.loadHtmlString(html, baseUrl: baseUrl);

  Future<void> runJavaScript(String script) =>
      _native?.runJavaScript(script) ?? _windows!.runJavaScript(script);

  Future<Object> runJavaScriptReturningResult(String script) =>
      _native?.runJavaScriptReturningResult(script) ??
      _windows!.runJavaScriptReturningResult(script);
}

class NavigationDelegate {
  const NavigationDelegate({this.onNavigationRequest, this.onWebResourceError});

  final native_webview.NavigationDecision Function(
    native_webview.NavigationRequest request,
  )?
  onNavigationRequest;
  final void Function(native_webview.WebResourceError error)?
  onWebResourceError;
}

class WebViewWidget extends StatelessWidget {
  const WebViewWidget({super.key, required this.controller});

  final WebViewController controller;

  @override
  Widget build(BuildContext context) => Platform.isWindows
      ? windows_webview.WebViewWidget(controller: controller._windows!)
      : native_webview.WebViewWidget(controller: controller._native!);
}
