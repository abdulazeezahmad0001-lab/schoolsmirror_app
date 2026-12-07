// student_result_api.dart
// Shared by student_results_hub_screen.dart and student_result_view_screen.dart
// API: https://schoolsmirror.com/flutter_student_result.php

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

// extensionless address first (a redirect from "*.php" turns POST into GET and loses the form data)
const List<String> _srUrls = [
  'https://schoolsmirror.com/flutter_student_result',
  'https://schoolsmirror.com/flutter_student_result.php',
];
int _srIdx = 0;

class SrApi {
  static Future<Map<String, dynamic>> call(String token, String action, [Map<String, String> fields = const {}]) async {
    final params = {'token': token, 'action': action, ...fields};
    // the PIN is never put in the address, only in the request body
    final query = {'token': token, 'action': action, for (final e in fields.entries) if (e.key != 'pin' && e.key != 'serial_pin') e.key: e.value};
    for (var attempt = 0; attempt < _srUrls.length; attempt++) {
      try {
        final res = await http
            .post(
              Uri.parse(_srUrls[_srIdx]).replace(queryParameters: query),
              headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8'},
              body: params,
            )
            .timeout(const Duration(seconds: 40));
        final d = jsonDecode(res.body);
        if (d is Map) return Map<String, dynamic>.from(d);
        throw const FormatException('Unexpected server response');
      } catch (_) {
        if (_srIdx < _srUrls.length - 1) {
          _srIdx++;
          continue;
        }
        return {'success': false, 'message': 'Network error. Check your connection and try again.'};
      }
    }
    return {'success': false, 'message': 'Network error. Check your connection and try again.'};
  }

  static bool isNet(Map<String, dynamic> r) => '${r['message']}'.startsWith('Network error');
}

Map<String, dynamic> srMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> srMaps(dynamic v) => v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : <Map<String, dynamic>>[];
int srInt(dynamic v) => v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
double srNum(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
String srStr(dynamic v) => v == null ? '' : '$v';

/// 72 -> "72", 72.5 -> "72.5", 72.456 -> "72.46"
String srFmt(dynamic v) {
  if (v == null || '$v'.isEmpty) return '–';
  final n = srNum(v);
  if (n == n.roundToDouble()) return n.toStringAsFixed(0);
  return n.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '');
}

Color? srParseColor(dynamic raw) {
  var h = srStr(raw).trim().replaceFirst('#', '');
  if (h.length == 3) h = h.split('').map((c) => '$c$c').join();
  if (h.length != 6 || int.tryParse(h, radix: 16) == null) return null;
  return Color(0xFF000000 | int.parse(h, radix: 16));
}

/// the admin's result colours (template colours set in Colour Settings), with the website's defaults as fallback
class ResultPalette {
  final Color primary, secondary, accent, textDark, textLight, background, cardBg, border, success, warning, danger;
  final String templateName, layout;
  const ResultPalette({
    required this.primary,
    required this.secondary,
    required this.accent,
    required this.textDark,
    required this.textLight,
    required this.background,
    required this.cardBg,
    required this.border,
    required this.success,
    required this.warning,
    required this.danger,
    required this.templateName,
    required this.layout,
  });

  factory ResultPalette.fromTemplate(dynamic template) {
    final t = srMap(template);
    final c = srMap(t['colors']);
    Color pick(String k, int fallback) => srParseColor(c[k]) ?? Color(fallback);
    return ResultPalette(
      primary: pick('primary_color', 0xFF3498DB),
      secondary: pick('secondary_color', 0xFF2C3E50),
      accent: pick('accent_color', 0xFFE74C3C),
      textDark: pick('text_dark', 0xFF2C3E50),
      textLight: pick('text_light', 0xFF95A5A6),
      background: pick('background', 0xFFECF0F1),
      cardBg: pick('card_bg', 0xFFFFFFFF),
      border: pick('border_color', 0xFFBDC3C7),
      success: pick('success_color', 0xFF27AE60),
      warning: pick('warning_color', 0xFFF39C12),
      danger: pick('danger_color', 0xFFC0392B),
      templateName: srStr(t['name']).isEmpty ? 'Default' : srStr(t['name']),
      layout: srStr(t['layout']),
    );
  }

  /// colour for a score: green from 70, amber from 50, red below
  Color forScore(num total) => total >= 70 ? success : (total >= 50 ? warning : danger);
}
