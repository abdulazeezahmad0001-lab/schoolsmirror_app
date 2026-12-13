// result_template_web.dart
// Shows the website's own result page (the template the admin chose) INSIDE the app, using the phone's web view.
// This is much faster and more dependable than turning the page into a PDF first: nothing is converted, the page
// simply appears (pinch to zoom). Saving it as a PDF is a separate, optional step that may take a while.
//
// pubspec.yaml needs:  webview_flutter   (run:  flutter pub add webview_flutter)

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

class TemplateWebView extends StatefulWidget {
  final String html;
  const TemplateWebView({super.key, required this.html});

  @override
  State<TemplateWebView> createState() => _TemplateWebViewState();
}

class _TemplateWebViewState extends State<TemplateWebView> {
  WebViewController? _c;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (kIsWeb) return; // the web view exists on Android / iPhone only
    _c = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.disabled) // the server already removed every script: only the design is shown
      ..setBackgroundColor(Colors.white)
      ..setNavigationDelegate(NavigationDelegate(
        onPageFinished: (_) {
          if (mounted) setState(() => _loading = false);
        },
        onWebResourceError: (_) {
          if (mounted) setState(() => _loading = false);
        },
        // stay on the result: never wander off to another page
        onNavigationRequest: (r) {
          final u = r.url;
          if (u == 'about:blank' || u.startsWith('data:') || u == 'https://schoolsmirror.com/' || u == 'https://schoolsmirror.com') return NavigationDecision.navigate;
          return r.isMainFrame ? NavigationDecision.prevent : NavigationDecision.navigate;
        },
      ))
      ..loadHtmlString(widget.html, baseUrl: 'https://schoolsmirror.com/');
    // never leave the spinner up forever
    Future.delayed(const Duration(seconds: 12), () {
      if (mounted && _loading) setState(() => _loading = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (kIsWeb || _c == null) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('The report card is shown in the phone app (Android / iPhone).', textAlign: TextAlign.center)));
    }
    return Stack(children: [
      WebViewWidget(controller: _c!),
      if (_loading) const Positioned.fill(child: ColoredBox(color: Colors.white, child: Center(child: CircularProgressIndicator()))),
    ]);
  }
}
