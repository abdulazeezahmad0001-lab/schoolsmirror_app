// flutter_student_result_pdf_screen.dart
// Admin: one student's result drawn with the template the admin chose for that class (the website's own design),
// shown straight away in the phone's web view (no waiting for a PDF). From the menu: save it as a PDF, or open the
// classic card (slides / Reveal).
// API: https://schoolsmirror.com/flutter_result_tools.php (action student_result_html)
// Needs: flutter_result_tools_api.dart, result_template_web.dart, result_template_pdf.dart, flutter_result_common.dart, flutter_result_card_screen.dart

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:printing/printing.dart';
import 'flutter_result_card_screen.dart';
import 'flutter_result_common.dart';
import 'flutter_result_tools_api.dart';
import 'result_template_pdf.dart';
import 'result_template_web.dart';

class FlutterStudentResultPdfScreen extends StatefulWidget {
  final String? token;
  final String idnumber, studentName;
  final int sessionId, termId, classId;
  const FlutterStudentResultPdfScreen({
    super.key,
    this.token,
    required this.idnumber,
    required this.studentName,
    required this.sessionId,
    required this.termId,
    required this.classId,
  });

  @override
  State<FlutterStudentResultPdfScreen> createState() => _FlutterStudentResultPdfScreenState();
}

class _FlutterStudentResultPdfScreenState extends State<FlutterStudentResultPdfScreen> {
  String? _token;
  bool _loading = true, _pdfBusy = false;
  String? _error;
  String _template = '';
  String? _html;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = await toolsToken(widget.token);
      _token = t;
      final r = await ToolsApi.call(t, 'student_result_html', {
        'idnumber': widget.idnumber,
        'session_id': '${widget.sessionId}',
        'term_id': '${widget.termId}',
        'class_id': '${widget.classId}',
      }).timeout(const Duration(seconds: 50));
      if (r['success'] != true) throw Exception(r['message'] ?? 'Could not load the result');
      final d = toolsMap(r['data']);
      final html = '${d['html'] ?? ''}';
      if (html.isEmpty) throw Exception('The report card came back empty. Try the classic card from the menu.');
      if (!mounted) return;
      setState(() {
        _html = html;
        _template = '${d['template_name'] ?? ''}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e'
            .replaceFirst('Exception: ', '')
            .replaceFirst('TimeoutException after 0:00:50.000000: Future not completed', 'The school server took too long to answer.');
        _loading = false;
      });
    }
  }

  void _classic() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => FlutterResultCardScreen(
        token: _token,
        idnumber: widget.idnumber,
        sessionId: widget.sessionId,
        termId: widget.termId,
        classId: widget.classId,
        studentName: widget.studentName,
      ),
    ));
  }

  Future<void> _savePdf() async {
    final html = _html;
    if (html == null || _pdfBusy) return;
    setState(() => _pdfBusy = true);
    try {
      // Primary path: convert the same HTML the web view is showing
      var bytes = await templateHtmlToPdfSafe(html);
      // Fallback: some devices choke on complex CSS — try a simplified print path via printing package
      if (bytes == null || bytes.isEmpty) {
        try {
          await Printing.layoutPdf(
            name: 'Result_${widget.studentName}'.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_'),
            onLayout: (format) async {
              final b = await templateHtmlToPdfSafe(html);
              if (b != null && b.isNotEmpty) return b;
              // last resort: empty → Printing will still show an error the user can dismiss
              return b ?? Uint8List(0);
            },
          );
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Opened the system print / PDF dialog.'),
              behavior: SnackBarBehavior.floating,
            ));
          }
          return;
        } catch (_) {}
      }
      if (!mounted) return;
      if (bytes == null || bytes.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('This phone could not make the template PDF. Open the classic card from the menu to download.'),
          behavior: SnackBarBehavior.floating,
          duration: Duration(seconds: 5),
        ));
        return;
      }
      await Printing.sharePdf(
        bytes: bytes,
        filename: 'Result_${widget.studentName}.pdf'.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_'),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text('PDF failed: $e. Try the classic card from the menu.'),
          behavior: SnackBarBehavior.floating,
        ));
      }
    } finally {
      if (mounted) setState(() => _pdfBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: resultLightTheme(),
      child: Scaffold(
        backgroundColor: kRBg,
        appBar: AppBar(
          elevation: 0,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          flexibleSpace: Container(decoration: const BoxDecoration(gradient: kRPurpleGradient)),
          title: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.studentName, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 17)),
            if (_template.isNotEmpty) Text('Template: $_template', style: const TextStyle(fontSize: 11.5, color: Colors.white70)),
          ]),
          actions: [
            PopupMenuButton<String>(
              onSelected: (v) {
                if (v == 'classic') _classic();
                if (v == 'reload') _load();
                if (v == 'pdf') _savePdf();
              },
              itemBuilder: (_) => [
                const PopupMenuItem(value: 'classic', child: ListTile(dense: true, leading: Icon(Icons.auto_awesome), title: Text('Classic card (slides)'))),
                PopupMenuItem(
                  value: 'pdf',
                  enabled: _html != null && !_pdfBusy,
                  child: ListTile(dense: true, leading: const Icon(Icons.picture_as_pdf), title: Text(_pdfBusy ? 'Preparing PDF…' : 'Save as PDF')),
                ),
                const PopupMenuItem(value: 'reload', child: ListTile(dense: true, leading: Icon(Icons.refresh), title: Text('Reload'))),
              ],
            ),
          ],
        ),
        body: _loading
            ? const Center(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  CircularProgressIndicator(color: kRPrimary),
                  SizedBox(height: 14),
                  Text('Opening the report card…', style: TextStyle(color: kRMuted)),
                ]),
              )
            : _error != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(mainAxisSize: MainAxisSize.min, children: [
                        const Icon(Icons.error_outline, color: Colors.red, size: 44),
                        const SizedBox(height: 10),
                        Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                        const SizedBox(height: 14),
                        Wrap(spacing: 10, children: [
                          ElevatedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Retry')),
                          OutlinedButton.icon(onPressed: _classic, icon: const Icon(Icons.auto_awesome), label: const Text('Classic card')),
                        ]),
                      ]),
                    ),
                  )
                // Use a scroll-friendly wrapper so left/right (and up/down) drag works on the report card
                : _ScrollableTemplateView(html: _html!),
      ),
    );
  }
}

/// Ensures the WebView claims both vertical and horizontal drag gestures so the
/// report card can be scrolled/panned left-right and up-down on small phones.
class _ScrollableTemplateView extends StatelessWidget {
  final String html;
  const _ScrollableTemplateView({required this.html});

  @override
  Widget build(BuildContext context) {
    // Prefer the existing TemplateWebView (handles baseUrl, CSS injection, etc.).
    // Wrap it so parent scrollables do not steal the horizontal drag.
    return GestureDetector(
      // Empty handlers so Flutter's GestureArena does not immediately reject
      // horizontal pans coming from the WebView on some Android versions.
      onHorizontalDragUpdate: (_) {},
      onVerticalDragUpdate: (_) {},
      child: TemplateWebView(
        html: html,
        // If your TemplateWebView accepts gestureRecognizers, pass them:
        // gestureRecognizers: {
        //   Factory<VerticalDragGestureRecognizer>(() => VerticalDragGestureRecognizer()),
        //   Factory<HorizontalDragGestureRecognizer>(() => HorizontalDragGestureRecognizer()),
        // },
      ),
    );
  }
}
