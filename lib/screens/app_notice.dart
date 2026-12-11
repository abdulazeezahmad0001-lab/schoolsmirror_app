// app_notice.dart
// The admin's "please update your app" pop-up. The notice is written on the website (app_notice_admin.php), switched
// ON or OFF there, and shown once when the home screen opens. It can be shown to everybody or only to people on an
// older version, and it can be "required" (cannot be closed until the app is updated).
// API: https://schoolsmirror.com/flutter_app_notice.php

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';
import 'app_version.dart';
import 'sm_ui.dart';

class AppNotice {
  static bool _checkedThisRun = false;

  /// [audience] = 'admin' (portal admin, sub-admin, teacher) or 'student'
  static Future<void> check(BuildContext context, String audience) async {
    if (_checkedThisRun) return;
    _checkedThisRun = true;
    Map<String, dynamic>? n;
    for (final url in ['https://schoolsmirror.com/flutter_app_notice', 'https://schoolsmirror.com/flutter_app_notice.php']) {
      try {
        final res = await http.get(Uri.parse(url).replace(queryParameters: {'audience': audience, 'version': kAppVersion})).timeout(const Duration(seconds: 12));
        final d = jsonDecode(res.body);
        if (d is Map && d['success'] == true && d['data'] is Map) {
          n = Map<String, dynamic>.from(d['data']);
          break;
        }
      } catch (_) {}
    }
    if (n == null || n['show'] != true || !context.mounted) return;
    final Map<String, dynamic> notice = n; // non-null copy (safe to use inside the dialog builder)

    final force = notice['force'] == true;
    final key = 'notice_seen_${notice['key']}';
    final prefs = await SharedPreferences.getInstance();
    if (!force && prefs.getBool(key) == true) return; // already closed by the user
    if (!context.mounted) return;

    final store = '${notice['store_url'] ?? ''}'.trim();
    await showDialog<void>(
      context: context,
      barrierDismissible: !force,
      barrierColor: SM.a(Colors.black, .65),
      builder: (ctx) => PopScope(
        canPop: !force,
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 24),
          child: Container(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 18),
            decoration: BoxDecoration(color: SM.sheet, borderRadius: BorderRadius.circular(28), border: Border.all(color: SM.glassLine), boxShadow: [BoxShadow(color: SM.a(SM.blueLight, .25), blurRadius: 40)]),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(shape: BoxShape.circle, gradient: SM.brand, boxShadow: [BoxShadow(color: SM.a(SM.blueLight, .5), blurRadius: 22)]),
                  child: const Icon(Icons.system_update_rounded, color: Colors.white, size: 32),
                ),
              ),
              const SizedBox(height: 16),
              Text('${notice['title'] ?? 'Update available'}', textAlign: TextAlign.center, style: const TextStyle(color: SM.text, fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 10),
              Flexible(child: SingleChildScrollView(child: Text('${notice['message'] ?? ''}', textAlign: TextAlign.center, style: const TextStyle(color: SM.muted, fontSize: 14, height: 1.5)))),
              const SizedBox(height: 18),
              if (store.isNotEmpty) SmButton(label: 'Update now', icon: Icons.download_rounded, onTap: () => launchUrl(Uri.parse(store), mode: LaunchMode.externalApplication)),
              if (!force) ...[
                const SizedBox(height: 6),
                TextButton(
                  onPressed: () async {
                    await prefs.setBool(key, true);
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: const Text('Later', style: TextStyle(color: SM.muted, fontWeight: FontWeight.w700)),
                ),
              ] else
                const Padding(padding: EdgeInsets.only(top: 8), child: Text('This update is required to keep using the app.', textAlign: TextAlign.center, style: TextStyle(color: SM.amber, fontSize: 12))),
            ]),
          ),
        ),
      ),
    );
  }
}
