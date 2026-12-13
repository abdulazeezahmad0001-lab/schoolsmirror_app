import 'dart:convert';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class ApiClient {
  static const String baseUrl = 'https://schoolsmirror.com';
  static String? _token;

  /// shown whenever the phone cannot reach the server
  static const String noNetworkMessage = 'No network connection';

  static Future<void> loadToken() async {
    // 1. Check memory first
    if (_token != null && _token!.isNotEmpty) return;

    // 2. If memory is empty, check SharedPreferences (LocalStorage in Web)
    final prefs = await SharedPreferences.getInstance();
    await prefs.reload(); // Force browser to check disk
    _token = prefs.getString('auth_token');
  }

  static String? get token => _token;

  /// remembers the signed-in session exactly the same way for password and fingerprint sign-in
  static Future<void> _storeSession(Map<String, dynamic> data) async {
    final token = data['token'] as String;
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', token);
    await prefs.setInt('user_id', (data['user_id'] is num) ? (data['user_id'] as num).toInt() : (int.tryParse('${data['user_id'] ?? ''}') ?? 0));
    await prefs.setInt('portaladmin_id', (data['portaladmin_id'] is num) ? (data['portaladmin_id'] as num).toInt() : (int.tryParse('${data['portaladmin_id'] ?? ''}') ?? 0));
    await prefs.setString('role', '${data['role'] ?? ''}');
    await prefs.setString('fullname', '${data['fullname'] ?? ''}');
  }

  static Map<String, dynamic> _noNetwork() => {'success': false, 'network_error': true, 'message': noNetworkMessage};

  /// POST to a flutter_*.php endpoint (extensionless address first, then ".php")
  static Future<Map<String, dynamic>> _post(String endpoint, Map<String, String> body, {Duration timeout = const Duration(seconds: 15)}) async {
    for (final url in ['$baseUrl/$endpoint', '$baseUrl/$endpoint.php']) {
      try {
        final res = await http.post(
          Uri.parse(url),
          headers: {'Content-Type': 'application/x-www-form-urlencoded', 'Accept': 'application/json', 'X-Requested-With': 'XMLHttpRequest'},
          body: body,
        ).timeout(timeout);
        final d = jsonDecode(res.body);
        if (d is Map) return Map<String, dynamic>.from(d);
      } catch (_) {
        // try the next address
      }
    }
    return _noNetwork();
  }

  static Future<Map<String, dynamic>> login({
    required String login,
    required String password,
    required String deviceId,
    bool isBiometric = false,
  }) async {
    try {
      final res = await http.post(
        Uri.parse('$baseUrl/flutter_login'),
        headers: {
          'Content-Type': 'application/x-www-form-urlencoded',
          'Accept': 'application/json',
          'X-Requested-With': 'XMLHttpRequest',
        },
        body: {
          'login': login,
          'password': password,
          'device_id': deviceId,
          'is_biometric': isBiometric ? '1' : '0',
        },
      ).timeout(const Duration(seconds: 15));

      final Map<String, dynamic> data = jsonDecode(res.body);

      if (data['success'] == true && data['data'] != null) {
        await _storeSession(Map<String, dynamic>.from(data['data']));
      }

      return data;
    } catch (e) {
      return _noNetwork();
    }
  }

  // ───────────── fingerprint sign-in (decided by the server, no password kept on the phone) ─────────────

  /// After the phone's fingerprint check passed: the server checks users.biometric_enabled and this phone's token.
  static Future<Map<String, dynamic>> biometricLogin({required String login, required String bioToken, required String deviceId}) async {
    final r = await _post('flutter_biometric', {'action': 'login', 'login': login, 'bio_token': bioToken, 'device_id': deviceId});
    if (r['success'] == true && r['data'] is Map) await _storeSession(Map<String, dynamic>.from(r['data']));
    return r;
  }

  /// why the last fingerprint call failed (shown to the user)
  static String bioError = '';

  /// Switch fingerprint sign-in ON for the signed-in account on this phone. Returns the per-device token, or null.
  static Future<String?> biometricEnable(String deviceId) async {
    bioError = '';
    await loadToken();
    if (_token == null || _token!.isEmpty) {
      bioError = 'Please sign in again, then switch fingerprint on.';
      return null;
    }
    final r = await _post('flutter_biometric', {'action': 'enable', 'token': _token!, 'device_id': deviceId});
    if (r['success'] == true && r['data'] is Map) {
      final t = '${(r['data'] as Map)['bio_token'] ?? ''}';
      if (t.isNotEmpty) return t;
    }
    bioError = r['network_error'] == true ? noNetworkMessage : '${r['message'] ?? 'The school server could not turn fingerprint on.'}';
    return null;
  }

  /// Does the school server already have fingerprint sign-in ON for this account on this phone?
  static Future<bool> biometricStatus(String deviceId) async {
    await loadToken();
    if (_token == null || _token!.isEmpty) return false;
    final r = await _post('flutter_biometric', {'action': 'status', 'token': _token!, 'device_id': deviceId}, timeout: const Duration(seconds: 8));
    return r['success'] == true && r['data'] is Map && (r['data'] as Map)['enabled'] == true;
  }

  /// Switch fingerprint sign-in OFF on the server for this phone (or [all] phones).
  static Future<bool> biometricDisable(String deviceId, {bool all = false}) async {
    await loadToken();
    if (_token == null || _token!.isEmpty) return false;
    final r = await _post('flutter_biometric', {'action': 'disable', 'token': _token!, 'device_id': deviceId, if (all) 'scope': 'all'});
    return r['success'] == true;
  }

  static Future<void> logout() async {
    _token = null;
    final prefs = await SharedPreferences.getInstance();
    // only the session is removed: "has seen onboarding", the remembered user and the fingerprint setting must survive a logout
    for (final k in ['auth_token', 'user_id', 'portaladmin_id', 'role', 'fullname']) {
      await prefs.remove(k);
    }
  }
}
