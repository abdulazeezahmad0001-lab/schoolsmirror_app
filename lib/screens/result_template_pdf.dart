// result_template_pdf.dart
// Shows a result exactly as the website draws it (the admin's chosen template).
// The server sends the website's own page as clean HTML; the `printing` package turns it into a PDF on the phone,
// which is shown with pinch-zoom, Share, Print and Save built in.
//   * Android / iPhone: works (uses the phone's own web engine).
//   * Needs internet while building: the page loads its fonts and icons from the web.

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:printing/printing.dart';

/// HTML (from the server) -> A4 PDF bytes. Throws if the device cannot do it.
Future<Uint8List> templateHtmlToPdf(String html) {
  return Printing.convertHtml(html: html, baseUrl: 'https://schoolsmirror.com/', format: PdfPageFormat.a4);
}

/// PDF preview with Share / Print built in.
class TemplatePdfView extends StatelessWidget {
  final Uint8List bytes;
  final String fileName;
  const TemplatePdfView({super.key, required this.bytes, required this.fileName});

  @override
  Widget build(BuildContext context) {
    final safe = fileName.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
    return PdfPreview(
      build: (_) async => bytes,
      pdfFileName: safe.endsWith('.pdf') ? safe : '$safe.pdf',
      canChangeOrientation: false,
      canChangePageFormat: false,
      canDebug: false,
      allowPrinting: true,
      allowSharing: true,
      initialPageFormat: PdfPageFormat.a4,
      maxPageWidth: 720,
      previewPageMargin: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      loadingWidget: const CircularProgressIndicator(),
    );
  }
}

/// The optional "save as PDF" step. It can be slow or fail on some phones, so it has a time limit and returns null instead of hanging.
Future<Uint8List?> templateHtmlToPdfSafe(String html, {Duration limit = const Duration(seconds: 45)}) async {
  try {
    return await templateHtmlToPdf(html).timeout(limit);
  } catch (_) {
    return null;
  }
}
