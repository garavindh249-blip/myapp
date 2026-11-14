import 'dart:async';

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

/// An in-app browser for a project's live demo.
///
/// Kept deliberately thin: it owns the navigation controller, a progress bar
/// and an error state, and it never changes the page's own behaviour. Sites that
/// refuse to be embedded (they send `X-Frame-Options` or a restrictive
/// `frame-ancestors`) are reported as such and offered an external browser —
/// that restriction is the hosting site's choice and is not worked around here.
class InAppBrowserScreen extends StatefulWidget {
  final Uri url;
  final String title;

  InAppBrowserScreen({super.key, required this.url, required this.title});

  @override
  State<InAppBrowserScreen> createState() => _InAppBrowserScreenState();
}

class _InAppBrowserScreenState extends State<InAppBrowserScreen> {
  WebViewController? _controller;
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();

    if (kIsWeb) {
      // webview_flutter has no platform implementation on web; open externally.
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        await launchUrl(widget.url, mode: LaunchMode.externalApplication);
        if (mounted) Navigator.of(context).pop();
      });
      return;
    }

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            // A redirect starts a new load, so the error has to be cleared or a
            // failed first hop would stick to the error screen.
            if (mounted) {
              setState(() {
                _loading = true;
                _error = null;
              });
            }
          },
          onProgress: (progress) {
            if (mounted && progress == 1.0 && _loading) {
              setState(() => _loading = false);
            }
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onWebResourceError: (error) {
            // Sub-resource failures also land here; replacing the whole page for
            // a missing image or an analytics beacon would be wrong. The flag is
            // nullable in webview_flutter, so an unknown frame is treated as the
            // main one — the safer error to show.
            if (error.isForMainFrame == false) return;
            if (mounted) {
              setState(() {
                _loading = false;
                _error = 'This page could not be loaded.';
              });
            }
          },
        ),
      )
      ..loadRequest(widget.url);
  }

  Future<bool> _onWillPop() async {
    if (_controller == null) return true;
    if (await _controller!.canGoBack()) {
      await _controller!.goBack();
      return false;
    }
    return true;
  }

  void _retry() {
    if (_controller == null) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    unawaited(_controller!.loadRequest(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _onWillPop() && mounted) {
          if (context.mounted) Navigator.of(context).pop();
        }
      },
      child: Scaffold(
        appBar: AppBar(
          title: Text(
            widget.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          actions: [
            IconButton(
              tooltip: 'Reload',
              icon: Icon(Icons.refresh),
              onPressed: _retry,
            ),
          ],
          bottom: _loading
              ? PreferredSize(
                  preferredSize: Size.fromHeight(2),
                  child: LinearProgressIndicator(minHeight: 2),
                )
              : null,
        ),
        body: kIsWeb
            ? Center(child: CircularProgressIndicator())
            : (_error != null
                ? _ErrorView(message: _error!, onRetry: _retry)
                : WebViewWidget(controller: _controller!)),
      ),
    );
  }
}

class _ErrorView extends StatelessWidget {
  final String message;
  final VoidCallback onRetry;

  const _ErrorView({required this.message, required this.onRetry});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.language, size: 48, color: Color(0xFF8B8AA0)),
            SizedBox(height: 16),
            Text(
              message,
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
            ),
            SizedBox(height: 8),
            Text(
              'The site may be down, or it may refuse to open inside an app.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: Color(0xFF6E6D80),
                height: 1.35,
              ),
            ),
            SizedBox(height: 20),
            FilledButton.icon(
              onPressed: onRetry,
              icon: Icon(Icons.refresh, size: 18),
              label: Text('Try again'),
            ),
          ],
        ),
      ),
    );
  }
}
