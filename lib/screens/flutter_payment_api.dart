// flutter_payment_api.dart
// Shared by flutter_payment_screen.dart (portal admin) and student_payment_screen.dart (student)
// API: https://schoolsmirror.com/flutter_payment.php
// No payment gateway: fees are paid by bank transfer / cash; the student marks "I have paid", the school verifies.

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../api/api_client.dart';

// extensionless address first (a redirect from "*.php" turns POST into GET and loses the form data)
const List<String> _payUrls = [
  'https://schoolsmirror.com/flutter_payment',
  'https://schoolsmirror.com/flutter_payment.php',
];
int _payIdx = 0;

class PayApi {
  static Future<Map<String, dynamic>> call(String token, String action, [Map<String, String> fields = const {}]) async {
    final params = {'token': token, 'action': action, ...fields};
    final query = {'token': token, 'action': action, for (final e in fields.entries) if (e.key != 'student_ids') e.key: e.value};
    for (var attempt = 0; attempt < _payUrls.length; attempt++) {
      try {
        final res = await http
            .post(
              Uri.parse(_payUrls[_payIdx]).replace(queryParameters: query),
              headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8'},
              body: params,
            )
            .timeout(const Duration(seconds: 40));
        final d = jsonDecode(res.body);
        if (d is Map) return Map<String, dynamic>.from(d);
        throw const FormatException('Unexpected server response');
      } catch (_) {
        if (_payIdx < _payUrls.length - 1) {
          _payIdx++;
          continue;
        }
        return {'success': false, 'message': 'Network error. Check your connection and try again.'};
      }
    }
    return {'success': false, 'message': 'Network error. Check your connection and try again.'};
  }

  static bool isNet(Map<String, dynamic> r) => '${r['message']}'.startsWith('Network error');
}

Future<String> payToken(String? given) async {
  if (given != null && given.isNotEmpty) return given;
  await ApiClient.loadToken();
  final t = ApiClient.token;
  if (t == null || t.isEmpty) throw Exception('Session expired. Please log in again.');
  return t;
}

Map<String, dynamic> payMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> payMaps(dynamic v) => v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : <Map<String, dynamic>>[];
int payInt(dynamic v) => v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
double payNum(dynamic v) => v is num ? v.toDouble() : (double.tryParse('${v ?? ''}') ?? 0);
String payStr(dynamic v) => v == null ? '' : '$v';

/// 12500 -> "₦12,500", 12500.5 -> "₦12,500.50"
String payNaira(num n) {
  final whole = n == n.roundToDouble();
  final s = n.toStringAsFixed(whole ? 0 : 2);
  final parts = s.split('.');
  final intPart = parts[0].replaceAllMapped(RegExp(r'(\d)(?=(\d{3})+(?!\d))'), (m) => '${m[1]},');
  return '₦$intPart${parts.length > 1 ? '.${parts[1]}' : ''}';
}

/// status key -> colour (paid green, partial amber, unpaid red, pending blue, no fee grey)
Color payStatusColor(String k) {
  switch (k) {
    case 'paid':
      return const Color(0xFF00B894);
    case 'partial':
      return const Color(0xFFF39C12);
    case 'unpaid':
      return const Color(0xFFE74C3C);
    case 'pending':
      return const Color(0xFF3498DB);
  }
  return const Color(0xFF95A5A6);
}

/// "2026-01-12 14:30:00" or "2026-01-12" -> "12 Jan 2026"
String payDate(dynamic v) {
  final d = DateTime.tryParse(payStr(v).replaceFirst(' ', 'T'));
  if (d == null) return payStr(v);
  const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
  return '${d.day} ${m[d.month - 1]} ${d.year}';
}
