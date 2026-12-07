// flutter_attendance_api.dart
// Shared by flutter_attendance_screen.dart (staff) and student_attendance_screen.dart (student)
// API: https://schoolsmirror.com/flutter_attendance.php

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../api/api_client.dart';

// extensionless address first (a redirect from "*.php" turns POST into GET and loses the form data)
const List<String> _atUrls = [
  'https://schoolsmirror.com/flutter_attendance',
  'https://schoolsmirror.com/flutter_attendance.php',
];
int _atIdx = 0;

class AtApi {
  static Future<Map<String, dynamic>> call(String token, String action, [Map<String, String> fields = const {}]) async {
    final params = {'token': token, 'action': action, ...fields};
    for (var attempt = 0; attempt < _atUrls.length; attempt++) {
      try {
        // the roster can be long, so the saved entries travel in the body only
        final query = {'token': token, 'action': action, for (final e in fields.entries) if (e.key != 'entries') e.key: e.value};
        final res = await http
            .post(
              Uri.parse(_atUrls[_atIdx]).replace(queryParameters: query),
              headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8'},
              body: params,
            )
            .timeout(const Duration(seconds: 40));
        final d = jsonDecode(res.body);
        if (d is Map) return Map<String, dynamic>.from(d);
        throw const FormatException('Unexpected server response');
      } catch (_) {
        if (_atIdx < _atUrls.length - 1) {
          _atIdx++;
          continue;
        }
        return {'success': false, 'message': 'Network error. Check your connection and try again.'};
      }
    }
    return {'success': false, 'message': 'Network error. Check your connection and try again.'};
  }

  static bool isNet(Map<String, dynamic> r) => '${r['message']}'.startsWith('Network error');
}

Future<String> atToken(String? given) async {
  if (given != null && given.isNotEmpty) return given;
  await ApiClient.loadToken();
  final t = ApiClient.token;
  if (t == null || t.isEmpty) throw Exception('Session expired. Please log in again.');
  return t;
}

Map<String, dynamic> atMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> atMaps(dynamic v) => v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : <Map<String, dynamic>>[];
int atInt(dynamic v) => v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
String atStr(dynamic v) => v == null ? '' : '$v';

const List<String> atStatuses = ['present', 'absent', 'late', 'excused'];

// same colours as the website (present green, absent red, late amber, excused purple)
Color atColor(String status) {
  switch (status) {
    case 'present':
      return const Color(0xFF00B894);
    case 'absent':
      return const Color(0xFFFF6B6B);
    case 'late':
      return const Color(0xFFF39C12);
    case 'excused':
      return const Color(0xFF6C5CE7);
  }
  return Colors.grey;
}

String atLabel(String status) => status.isEmpty ? '' : status[0].toUpperCase() + status.substring(1);

String atDateStr(DateTime d) => '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

const List<String> atMonthNames = ['January', 'February', 'March', 'April', 'May', 'June', 'July', 'August', 'September', 'October', 'November', 'December'];
const List<String> atWeekdayShort = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// "2026-01-12" -> "Mon, 12 Jan 2026"
String atNiceDate(String ymd) {
  final d = DateTime.tryParse(ymd);
  if (d == null) return ymd;
  return '${atWeekdayShort[d.weekday - 1]}, ${d.day} ${atMonthNames[d.month - 1].substring(0, 3)} ${d.year}';
}
