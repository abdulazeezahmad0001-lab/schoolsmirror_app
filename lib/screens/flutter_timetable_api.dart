// flutter_timetable_api.dart
// Shared by flutter_timetable_screen.dart (staff) and student_timetable_screen.dart (student)
// API: https://schoolsmirror.com/flutter_timetable.php

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../api/api_client.dart';

// extensionless address first (a redirect from "*.php" turns POST into GET and loses the form data)
const List<String> _ttUrls = [
  'https://schoolsmirror.com/flutter_timetable',
  'https://schoolsmirror.com/flutter_timetable.php',
];
int _ttIdx = 0;

class TtApi {
  static Future<Map<String, dynamic>> call(String token, String action, [Map<String, String> fields = const {}]) async {
    final params = {'token': token, 'action': action, ...fields};
    for (var attempt = 0; attempt < _ttUrls.length; attempt++) {
      try {
        final res = await http
            .post(
              Uri.parse(_ttUrls[_ttIdx]).replace(queryParameters: params),
              headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8'},
              body: params,
            )
            .timeout(const Duration(seconds: 30));
        final d = jsonDecode(res.body);
        if (d is Map) return Map<String, dynamic>.from(d);
        throw const FormatException('Unexpected server response');
      } catch (_) {
        if (_ttIdx < _ttUrls.length - 1) {
          _ttIdx++;
          continue;
        }
        return {'success': false, 'message': 'Network error. Check your connection and try again.'};
      }
    }
    return {'success': false, 'message': 'Network error. Check your connection and try again.'};
  }

  /// true when the failure was the phone being offline (not a server answer)
  static bool isNet(Map<String, dynamic> r) => '${r['message']}'.startsWith('Network error');
}

Future<String> ttToken(String? given) async {
  if (given != null && given.isNotEmpty) return given;
  await ApiClient.loadToken();
  final t = ApiClient.token;
  if (t == null || t.isEmpty) throw Exception('Session expired. Please log in again.');
  return t;
}

Map<String, dynamic> ttMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> ttMaps(dynamic v) => v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : <Map<String, dynamic>>[];
int ttInt(dynamic v) => v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
String ttStr(dynamic v) => v == null ? '' : '$v';

/// "#4a69bd" -> Color
Color ttColor(dynamic hex, Color fallback) {
  var h = ttStr(hex).trim().replaceFirst('#', '');
  if (h.length != 6 || int.tryParse(h, radix: 16) == null) return fallback;
  return Color(0xFF000000 | int.parse(h, radix: 16));
}

String ttHex(Color c) => '#${(c.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

const List<String> ttDays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];
const List<String> ttSwatches = ['#4a69bd', '#e55039', '#78e08f', '#f6b93b', '#8e44ad', '#00b894', '#0984e3', '#e84393'];

/// index of today in [ttDays] (Sunday -> Monday)
int ttTodayIndex() {
  final i = DateTime.now().weekday - 1; // Mon = 0 … Sun = 6
  return i > 5 ? 0 : i;
}

/// "HH:MM" -> minutes since midnight
int ttMinutes(String hhmm) {
  final p = hhmm.split(':');
  if (p.length < 2) return 0;
  return (int.tryParse(p[0]) ?? 0) * 60 + (int.tryParse(p[1]) ?? 0);
}
