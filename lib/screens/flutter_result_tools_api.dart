// flutter_result_tools_api.dart
// Shared by flutter_select_template_screen.dart and flutter_download_results_screen.dart
// API: https://schoolsmirror.com/flutter_result_tools.php
//
// pubspec.yaml needs:  http, url_launcher

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import '../api/api_client.dart';
import 'flutter_result_common.dart';

// extensionless address first (a redirect from "*.php" turns POST into GET and loses the form data)
const List<String> _toolsUrls = [
  'https://schoolsmirror.com/flutter_result_tools',
  'https://schoolsmirror.com/flutter_result_tools.php',
];
int _toolsIdx = 0;

class ToolsApi {
  /// POST an action. Fields are also sent in the address so nothing is lost if the server redirects.
  static Future<Map<String, dynamic>> call(String token, String action, [Map<String, String> fields = const {}]) async {
    final params = {'token': token, 'action': action, ...fields};
    for (var attempt = 0; attempt < _toolsUrls.length; attempt++) {
      try {
        final res = await http
            .post(
              Uri.parse(_toolsUrls[_toolsIdx]).replace(queryParameters: params),
              headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8'},
              body: params,
            )
            .timeout(const Duration(seconds: 30));
        final d = jsonDecode(res.body);
        if (d is Map) return Map<String, dynamic>.from(d);
        throw const FormatException('Unexpected server response');
      } catch (_) {
        if (_toolsIdx < _toolsUrls.length - 1) {
          _toolsIdx++;
          continue;
        }
        return {'success': false, 'message': 'Network error. Check your connection and try again.'};
      }
    }
    return {'success': false, 'message': 'Network error. Check your connection and try again.'};
  }
}

/// The template (and colours) that applies to a result, resolved on the server exactly like displayResult.php.
class ResultTemplateInfo {
  final String? key;
  final String name, layout, source;
  final bool isDefault;
  final Map<String, Color> colors;
  const ResultTemplateInfo({required this.key, required this.name, required this.layout, required this.source, required this.isDefault, required this.colors});

  factory ResultTemplateInfo.fromJson(Map<String, dynamic> j) {
    final colors = <String, Color>{};
    toolsMap(j['colors']).forEach((k, v) {
      final c = toolsParseColor('$v');
      if (c != null) colors[k] = c;
    });
    return ResultTemplateInfo(
      key: j['template_key'] == null ? null : '${j['template_key']}',
      name: '${j['name'] ?? 'Default'}',
      layout: '${j['layout'] ?? 'displayresult_default'}',
      source: '${j['source'] ?? 'default'}',
      isDefault: j['is_default'] == true,
      colors: colors,
    );
  }

  /// colour by its template key (primary_color, secondary_color, accent_color, text_dark, background, card_bg ...)
  Color color(String key, Color fallback) => colors[key] ?? fallback;
}

/// "#3498db", "#39d" or "3498db" -> Color (null when it is not a hex colour)
Color? toolsParseColor(String? raw) {
  var h = (raw ?? '').trim().replaceFirst('#', '');
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  if (h.length != 6 || int.tryParse(h, radix: 16) == null) return null;
  return Color(0xFF000000 | int.parse(h, radix: 16));
}

class ToolsTemplateApi {
  ToolsTemplateApi._();

  /// template for a whole class (null when it could not be loaded)
  static Future<ResultTemplateInfo?> forClass(String token, int classId, int sessionId, int termId) async {
    final r = await ToolsApi.call(token, 'class_template', {'class_id': '$classId', 'session_id': '$sessionId', 'term_id': '$termId'});
    return r['success'] == true ? ResultTemplateInfo.fromJson(toolsMap(r['data'])) : null;
  }

  /// template for one student. Admin passes [idnumber]; a student logged in passes nothing and gets his/her own.
  static Future<ResultTemplateInfo?> forStudent(String token, int sessionId, int termId, {String? idnumber, int? classId}) async {
    final r = await ToolsApi.call(token, 'student_template', {
      'session_id': '$sessionId',
      'term_id': '$termId',
      if (idnumber != null && idnumber.isNotEmpty) 'idnumber': idnumber,
      if (classId != null && classId > 0) 'class_id': '$classId',
    });
    return r['success'] == true ? ResultTemplateInfo.fromJson(toolsMap(r['data'])) : null;
  }
}

Future<String> toolsToken(String? given) async {
  if (given != null && given.isNotEmpty) return given;
  await ApiClient.loadToken();
  final t = ApiClient.token;
  if (t == null || t.isEmpty) throw Exception('Session expired. Please log in again.');
  return t;
}

Map<String, dynamic> toolsMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> toolsMaps(dynamic v) => v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : <Map<String, dynamic>>[];
int toolsInt(dynamic v) => v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
double toolsDouble(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);

String toolsNaira(num n) {
  final s = n.toStringAsFixed(n == n.roundToDouble() ? 0 : 2);
  return '₦${s.replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},')}';
}

void toolsToast(BuildContext context, String m, {bool error = false}) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : kRGreen, behavior: SnackBarBehavior.floating));
}

/// Opens the Flutterwave page in the browser, then waits for the user to come back and tap "Verify payment".
/// Returns the server's confirmation message once the payment is confirmed, or null if cancelled.
Future<String?> toolsPayAndVerify(BuildContext context, String token, String paymentUrl, String txRef, {String title = 'Complete payment'}) async {
  try {
    final ok = await launchUrl(Uri.parse(paymentUrl), mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) toolsToast(context, 'Could not open the payment page.', error: true);
    if (!ok) return null;
  } catch (_) {
    if (context.mounted) toolsToast(context, 'Could not open the payment page.', error: true);
    return null;
  }
  if (!context.mounted) return null;

  var busy = false;
  String? note;
  return showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) => AlertDialog(
        title: Text(title),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Finish the payment in your browser, then come back here and tap “Verify payment”.'),
          if (note != null) ...[
            const SizedBox(height: 12),
            Text(note!, style: const TextStyle(color: Colors.red, fontSize: 13)),
          ],
        ]),
        actions: [
          TextButton(onPressed: busy ? null : () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: busy
                ? null
                : () async {
                    setS(() {
                      busy = true;
                      note = null;
                    });
                    final r = await ToolsApi.call(token, 'verify_payment', {'tx_ref': txRef});
                    if (!ctx.mounted) return;
                    if (r['success'] == true) {
                      Navigator.pop(ctx, '${r['message'] ?? 'Payment confirmed.'}');
                    } else {
                      setS(() {
                        busy = false;
                        note = '${r['message'] ?? 'Payment not confirmed yet.'}';
                      });
                    }
                  },
            child: busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : const Text('Verify payment'),
          ),
        ],
      ),
    ),
  );
}
