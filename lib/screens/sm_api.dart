// lib/screens/sm_api.dart — one tiny client for the newer endpoints
// (flutter_pins, flutter_vote, flutter_staff, flutter_student_results …)
// Tries the extensionless address first (a redirect from "*.php" would drop the POST body), then the other form.

import 'dart:async';
import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

class SmFile {
  final String field, path, name, mime;
  const SmFile(this.field, this.path, this.name, this.mime);
}

class SmApi {
  final String endpoint; // e.g. 'flutter_pins'
  SmApi(this.endpoint);

  int _idx = 0;
  List<String> get _urls => ['https://schoolsmirror.com/$endpoint', 'https://schoolsmirror.com/$endpoint.php'];

  static bool isNet(Map<String, dynamic> r) => r['network'] == true;

  static Map<String, dynamic> _decode(String body) {
    try {
      final i = body.indexOf('{');
      final d = jsonDecode(i > 0 ? body.substring(i) : body);
      if (d is Map<String, dynamic>) return d;
    } catch (_) {}
    return {'success': false, 'message': 'Unexpected server response'};
  }

  static bool _retry(Map<String, dynamic> d) {
    final m = '${d['message'] ?? ''}';
    return d['success'] != true && (m == 'Unexpected server response' || m.startsWith('Missing token') || m.startsWith('The server received this request as') || m.startsWith('The data was lost'));
  }

  Future<Map<String, dynamic>> call(String token, String action, {Map<String, String> form = const {}, List<SmFile>? files, int timeout = 25}) async {
    var idx = _idx;
    var net = false;
    Map<String, dynamic> last = {'success': false, 'message': 'Unexpected server response'};
    for (var t = 0; t < _urls.length; t++) {
      try {
        final uri = Uri.parse(_urls[idx]).replace(queryParameters: {'token': token, 'action': action, if (files == null) ...form});
        final http.Response res;
        if (files == null) {
          res = await http.post(uri, headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8'}, body: {'token': token, 'action': action, ...form}).timeout(Duration(seconds: timeout));
        } else {
          final req = http.MultipartRequest('POST', uri)..fields.addAll({'token': token, 'action': action, ...form});
          for (final f in files) {
            final p = f.mime.split('/');
            req.files.add(await http.MultipartFile.fromPath(f.field, f.path, filename: f.name, contentType: MediaType(p.first, p.length > 1 ? p.last : 'octet-stream')));
          }
          res = await http.Response.fromStream(await req.send().timeout(Duration(seconds: timeout)));
        }
        last = _decode(res.body);
        if (_retry(last) && t < _urls.length - 1) {
          idx = (idx + 1) % _urls.length;
          continue;
        }
        _idx = idx;
        return last;
      } catch (_) {
        net = true;
        idx = (idx + 1) % _urls.length;
      }
    }
    return net ? {'success': false, 'network': true, 'message': 'No internet connection.'} : last;
  }
}

int? smInt(dynamic v) => v == null ? null : int.tryParse('$v');
double? smDouble(dynamic v) => v == null ? null : double.tryParse('$v');
String smStr(dynamic v) => v == null ? '' : '$v';
List<Map<String, dynamic>> smMaps(dynamic v) => (v is List ? v : []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
Map<String, dynamic> smMap(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
/// ₦ with thousands separators
String smNaira(num v) {
  final s = v.toStringAsFixed(v % 1 == 0 ? 0 : 2);
  final parts = s.split('.');
  final whole = parts[0].replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (m) => ',');
  return '₦$whole${parts.length > 1 ? '.${parts[1]}' : ''}';
}
