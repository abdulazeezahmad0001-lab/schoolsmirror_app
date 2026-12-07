// flutter_student_result_pdf_screen.dart
// Admin: one student's result drawn with the template the admin chose for that class (the website's own design),
// ready to view, share, print or save as a PDF. Opened from Download Results.
// API: https://schoolsmirror.com/flutter_result_tools.php (action student_result_html)
// Needs: flutter_result_tools_api.dart, result_template_pdf.dart, flutter_result_common.dart, flutter_result_card_screen.dart

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'flutter_result_card_screen.dart';
import 'flutter_result_common.dart';
import 'flutter_result_tools_api.dart';
import 'result_template_pdf.dart';

class FlutterStudentResultPdfScreen extends StatefulWidget {
  final String? token;
  final String idnumber, studentName;
  final int sessionId, termId, classId;
  const FlutterStudentResultPdfScreen({super.key, this.token, required this.idnumber, required this.studentName, required this.sessionId, required this.termId, required this.classId});

  @override
  State<FlutterStudentResultPdfScreen> createState() => _FlutterStudentResultPdfScreenState();
}

class _FlutterStudentResultPdfScreenState extends State<FlutterStudentResultPdfScreen> {
  String? _token;
  bool _loading = true;
  String? _error;
  String _template = '';
  Uint8List? _bytes;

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
      });
      if (r['success'] != true) throw Exception(r['message'] ?? 'Could not load the result');
      final d = toolsMap(r['data']);
      final bytes = await templateHtmlToPdf('${d['html']}');
      if (!mounted) return;
      setState(() {
        _bytes = bytes;
        _template = '${d['template_name'] ?? ''}';
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e'.replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  void _classic() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => FlutterResultCardScreen(token: _token, idnumber: widget.idnumber, sessionId: widget.sessionId, termId: widget.termId, classId: widget.classId, studentName: widget.studentName),
    ));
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
              },
              itemBuilder: (_) => const [
                PopupMenuItem(value: 'reload', child: ListTile(dense: true, leading: Icon(Icons.refresh), title: Text('Reload'))),
                PopupMenuItem(value: 'classic', child: ListTile(dense: true, leading: Icon(Icons.auto_awesome), title: Text('Classic card (Reveal)'))),
              ],
            ),
          ],
        ),
        body: _loading
            ? const Center(child: Column(mainAxisSize: MainAxisSize.min, children: [CircularProgressIndicator(color: kRPrimary), SizedBox(height: 14), Text('Building the report card…', style: TextStyle(color: kRMuted))]))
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
                : TemplatePdfView(bytes: _bytes!, fileName: 'Result_${widget.studentName}'),
      ),
    );
  }
}
