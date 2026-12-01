// lib/screens/staff_profile_screen.dart — Profile + Settings for admin, sub-admin and teacher accounts
// (opened from the admin home menu: "Profile" and "System Settings").
// Contains: details, photo, dark mode, notifications, fingerprint login, change password, logout.

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../api/api_client.dart';
import '../services/app_flags.dart';
import '../services/auth_helper.dart';
import '../services/biometric_service.dart';
import 'push_notification_service.dart';
import 'sm_api.dart';
import 'sm_ui.dart';

class StaffProfileScreen extends StatefulWidget {
  final String token;
  final bool settingsFirst; // true when opened from "System Settings"
  const StaffProfileScreen({super.key, required this.token, this.settingsFirst = false});

  @override
  State<StaffProfileScreen> createState() => _StaffProfileScreenState();
}

class _StaffProfileScreenState extends State<StaffProfileScreen> {
  final _api = SmApi('flutter_staff');
  final _picker = ImagePicker();
  final _scroll = ScrollController();
  final _settingsKey = GlobalKey();
  bool _loading = true, _offline = false, _uploading = false;
  String? _error;
  Map<String, dynamic> _p = {};
  bool _pushOn = true, _bioAvail = false, _bioOn = false;

  @override
  void initState() {
    super.initState();
    _load();
    _loadSettings();
    if (widget.settingsFirst) {
      WidgetsBinding.instance.addPostFrameCallback((_) => Future.delayed(const Duration(milliseconds: 500), () {
            final c = _settingsKey.currentContext;
            if (c != null && mounted) Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic);
          }));
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final r = await _api.call(widget.token, 'profile');
    if (!mounted) return;
    if (r['success'] == true) {
      final d = smMap(r['data']);
      try {
        final prefs = await SharedPreferences.getInstance();
        await prefs.setString('staff_profile_cache', '${d['fullname']}|${d['role']}|${smMap(d['school'])['name']}');
      } catch (_) {}
      setState(() {
        _p = d;
        _offline = false;
        _error = null;
        _loading = false;
      });
    } else if (SmApi.isNet(r)) {
      final last = await AppFlags.lastLogin();
      setState(() {
        _p = {'fullname': last.name, 'role': last.role, 'idnumber': last.id, 'school': {'name': ''}, 'extra': {}, 'can_change_password': false, 'can_upload_photo': false};
        _offline = true;
        _loading = false;
      });
    } else {
      setState(() {
        _error = smStr(r['message']);
        _loading = false;
      });
    }
  }

  Future<void> _loadSettings() async {
    final prefs = await SharedPreferences.getInstance();
    var avail = false, on = false;
    try {
      avail = await BiometricService.isAvailable();
      on = avail && await BiometricService.isEnrolled();
    } catch (_) {}
    if (mounted) setState(() {
          _pushOn = prefs.getBool('push_enabled') ?? true;
          _bioAvail = avail;
          _bioOn = on;
        });
  }

  Future<void> _changePhoto() async {
    final src = await smSheet<ImageSource>(
      context,
      (ctx) => SmSheetFrameFit(
        title: 'Profile photo',
        icon: Icons.photo_camera_rounded,
        child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), child: Column(mainAxisSize: MainAxisSize.min, children: [
          SmButton(label: 'Take a photo', icon: Icons.photo_camera_rounded, onTap: () => Navigator.pop(ctx, ImageSource.camera)),
          const SizedBox(height: 10),
          SmButton(label: 'Choose from gallery', icon: Icons.photo_library_rounded, outline: true, onTap: () => Navigator.pop(ctx, ImageSource.gallery)),
        ])),
      ),
    );
    if (src == null) return;
    try {
      final x = await _picker.pickImage(source: src, imageQuality: 85, maxWidth: 1000, maxHeight: 1000);
      if (x == null) return;
      setState(() => _uploading = true);
      final n = x.name.toLowerCase();
      final r = await _api.call(widget.token, 'upload_photo', files: [SmFile('photo', x.path, x.name.isEmpty ? 'photo.jpg' : x.name, n.endsWith('.png') ? 'image/png' : (n.endsWith('.webp') ? 'image/webp' : 'image/jpeg'))], timeout: 90);
      if (!mounted) return;
      setState(() => _uploading = false);
      if (r['success'] == true) {
        setState(() => _p['image_url'] = smStr(smMap(r['data'])['image_url']));
        smToast(context, 'Photo updated.');
      } else {
        smToast(context, SmApi.isNet(r) ? 'No internet connection.' : smStr(r['message']), kind: SmKind.error);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _uploading = false);
        smToast(context, 'Could not use that photo.', kind: SmKind.error);
      }
    }
  }

  Future<void> _togglePush(bool v) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('push_enabled', v);
    setState(() => _pushOn = v);
    if (v) {
      await PushNotificationService.instance.start(authToken: widget.token);
      if (mounted) smToast(context, 'Notifications are on for this phone.');
    } else {
      await PushNotificationService.instance.unregister();
      if (mounted) smToast(context, 'Notifications are off for this phone.', kind: SmKind.warn);
    }
  }

  Future<void> _testPush() async {
    final msg = await PushNotificationService.instance.sendTest(widget.token);
    if (mounted) smToast(context, msg, kind: msg.toLowerCase().contains('sent') ? SmKind.success : SmKind.warn);
  }

  Future<String?> _askPassword(String title, String text) async {
    final c = TextEditingController();
    var hide = true;
    final res = await smSheet<String>(
      context,
      (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AnimatedPadding(
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SmSheetFrameFit(
            title: title,
            icon: Icons.lock_rounded,
            child: Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), child: Column(mainAxisSize: MainAxisSize.min, children: [
              Text(text, style: const TextStyle(color: SM.muted, fontSize: 13.5, height: 1.4)),
              const SizedBox(height: 14),
              TextField(controller: c, obscureText: hide, autofocus: true, style: const TextStyle(color: SM.text, fontWeight: FontWeight.w600), cursorColor: SM.orange,
                  decoration: smInput('Your password', icon: Icons.lock_outline_rounded, accent: SM.orange, suffix: IconButton(icon: Icon(hide ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: SM.muted), onPressed: () => setS(() => hide = !hide)))),
              const SizedBox(height: 16),
              SmButton(label: 'Continue', icon: Icons.check_rounded, onTap: () => Navigator.pop(ctx, c.text)),
            ])),
          ),
        ),
      ),
    );
    c.dispose();
    return (res == null || res.isEmpty) ? null : res;
  }

  Future<void> _toggleBio(bool v) async {
    if (!v) {
      await BiometricService.disable();
      setState(() => _bioOn = false);
      if (mounted) smToast(context, 'Fingerprint login is off.', kind: SmKind.warn);
      return;
    }
    final pass = await _askPassword('Turn on fingerprint', 'Enter your password once to confirm it is you.');
    if (pass == null) return;
    final last = await AppFlags.lastLogin();
    try {
      final r = await ApiClient.login(login: last.id, password: pass, deviceId: 'flutter_device');
      if (r['success'] != true) {
        if (mounted) smToast(context, 'That password is not correct.', kind: SmKind.error);
        return;
      }
      await BiometricService.enable(last.id, pass);
      if (mounted) {
        setState(() => _bioOn = true);
        smToast(context, 'Fingerprint login is on.');
      }
    } catch (_) {
      if (mounted) smToast(context, 'Could not turn on fingerprint. Check your internet.', kind: SmKind.error);
    }
  }

  Future<void> _changePassword() async {
    final cur = TextEditingController(), nw = TextEditingController(), rep = TextEditingController();
    String? err;
    var busy = false, hide = true;
    await smSheet<void>(
      context,
      (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AnimatedPadding(
          duration: const Duration(milliseconds: 120),
          padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
          child: SmSheetFrameFit(
            title: 'Change password',
            icon: Icons.key_rounded,
            child: Padding(padding: const EdgeInsets.fromLTRB(16, 4, 16, 20), child: Column(mainAxisSize: MainAxisSize.min, children: [
              if (err != null) Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: SM.a(SM.rose, .13), borderRadius: BorderRadius.circular(14), border: Border.all(color: SM.a(SM.rose, .5))), child: Row(children: [const Icon(Icons.error_outline_rounded, color: SM.rose, size: 19), const SizedBox(width: 8), Expanded(child: Text(err!, style: const TextStyle(color: SM.text, fontSize: 13)))])),
              for (final f in [[cur, 'Current password'], [nw, 'New password (min. 6 characters)'], [rep, 'Repeat new password']]) ...[
                TextField(controller: f[0] as TextEditingController, obscureText: hide, style: const TextStyle(color: SM.text, fontWeight: FontWeight.w600), cursorColor: SM.orange,
                    decoration: smInput(f[1] as String, icon: Icons.lock_outline_rounded, accent: SM.orange, suffix: IconButton(icon: Icon(hide ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: SM.muted), onPressed: () => setS(() => hide = !hide)))),
                const SizedBox(height: 12),
              ],
              SmButton(
                label: 'Update password',
                icon: Icons.check_rounded,
                gradient: SM.hot,
                glow: SM.orange,
                loading: busy,
                onTap: () async {
                  if (cur.text.isEmpty || nw.text.isEmpty) return setS(() => err = 'Please fill in all the boxes.');
                  if (nw.text.length < 6) return setS(() => err = 'The new password must be at least 6 characters.');
                  if (nw.text != rep.text) return setS(() => err = 'The two new passwords do not match.');
                  setS(() {
                    busy = true;
                    err = null;
                  });
                  final r = await _api.call(widget.token, 'change_password', form: {'current_password': cur.text, 'new_password': nw.text});
                  if (r['success'] == true) {
                    if (_bioOn) {
                      try {
                        await BiometricService.disable();
                      } catch (_) {}
                    }
                    if (ctx.mounted) Navigator.pop(ctx);
                    if (mounted) {
                      setState(() => _bioOn = false);
                      smToast(context, _bioAvail ? 'Password changed. Turn fingerprint login on again.' : 'Password changed successfully.');
                    }
                  } else {
                    setS(() {
                      busy = false;
                      err = SmApi.isNet(r) ? 'No internet connection.' : smStr(r['message']);
                    });
                  }
                },
              ),
            ])),
          ),
        ),
      ),
    );
    cur.dispose();
    nw.dispose();
    rep.dispose();
  }

  Future<void> _confirmLogout() async {
    final ok = await smConfirm(context, 'Log out?', 'You will need your password (or fingerprint) to sign in again.', yes: 'Log out', destructive: true, icon: Icons.logout_rounded);
    if (ok == true && mounted) await logoutUser(context);
  }

  String _roleLabel(String r) => r == 'portaladmin' ? 'Portal admin' : (r == 'subadmin' ? 'Sub-admin' : (r == 'teacher' ? 'Teacher' : r));

  @override
  Widget build(BuildContext context) {
    final school = smMap(_p['school']);
    final extra = smMap(_p['extra']);
    final labels = {'phone': 'Phone', 'email': 'Email', 'address': 'Address'};
    return Scaffold(
      backgroundColor: SM.bg1,
      body: SmBackground(
        child: SafeArea(
          child: Column(children: [
            SmTopBar(title: widget.settingsFirst ? 'Settings' : 'My profile', subtitle: 'Profile and settings', onBack: () => Navigator.of(context).maybePop()),
            Expanded(
              child: _loading
                  ? const Center(child: SmLogoLoader(size: 100))
                  : _error != null
                      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: SmGlass(radius: 26, padding: const EdgeInsets.all(22), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off_rounded, size: 46, color: SM.amber), const SizedBox(height: 10), Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: SM.text)), const SizedBox(height: 16), SmButton(label: 'Try again', onTap: () { setState(() => _loading = true); _load(); })]))))
                      : ListView(controller: _scroll, padding: const EdgeInsets.fromLTRB(16, 6, 16, 40), children: [
                          if (_offline) Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: SM.a(SM.amber, .13), borderRadius: BorderRadius.circular(16), border: Border.all(color: SM.a(SM.amber, .45))), child: const Row(children: [Icon(Icons.wifi_off_rounded, color: SM.amber, size: 20), SizedBox(width: 10), Expanded(child: Text('Offline — some details are not available.', style: TextStyle(color: SM.text, fontSize: 13)))])),
                          SmGlass(
                            radius: 30,
                            padding: const EdgeInsets.all(20),
                            gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [SM.a(SM.blueLight, .28), SM.a(SM.violet, .12)]),
                            border: SM.a(SM.blueLight, .4),
                            child: Column(children: [
                              SmPress(
                                onTap: (_uploading || _p['can_upload_photo'] != true) ? null : _changePhoto,
                                child: Stack(clipBehavior: Clip.none, children: [
                                  SmAvatar(url: smStr(_p['image_url']), name: smStr(_p['fullname']).isEmpty ? smStr(school['name']) : smStr(_p['fullname']), size: 92),
                                  if (_p['can_upload_photo'] == true)
                                    Positioned(right: 0, bottom: 0, child: Container(width: 34, height: 34, decoration: BoxDecoration(gradient: SM.hot, shape: BoxShape.circle, border: Border.all(color: SM.bg1, width: 3)), child: _uploading ? const Padding(padding: EdgeInsets.all(8), child: CircularProgressIndicator(strokeWidth: 2.4, color: Colors.white)) : const Icon(Icons.photo_camera_rounded, size: 16, color: Colors.white))),
                                ]),
                              ),
                              const SizedBox(height: 14),
                              Text(smStr(_p['fullname']).isEmpty ? (smStr(school['name']).isEmpty ? 'My account' : smStr(school['name'])) : smStr(_p['fullname']), textAlign: TextAlign.center, style: const TextStyle(color: SM.text, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4, height: 1.2)),
                              const SizedBox(height: 10),
                              Wrap(alignment: WrapAlignment.center, spacing: 8, runSpacing: 8, children: [
                                SmPill(_roleLabel(smStr(_p['role'])), color: SM.orange, icon: Icons.verified_user_rounded),
                                if (smStr(school['name']).isNotEmpty) SmPill(smStr(school['name']), color: SM.cyan, icon: Icons.school_rounded),
                              ]),
                            ]),
                          ),
                          const SmSectionTitle('Details'),
                          SmGlass(radius: 26, padding: const EdgeInsets.fromLTRB(18, 8, 18, 12), child: Column(children: [
                            _row(Icons.person_rounded, 'Name', smStr(_p['fullname'])),
                            _row(Icons.shield_rounded, 'Role', _roleLabel(smStr(_p['role']))),
                            if (smStr(_p['idnumber']).isNotEmpty) _row(Icons.badge_rounded, 'ID', smStr(_p['idnumber'])),
                            if (smStr(school['name']).isNotEmpty) _row(Icons.school_rounded, 'School', smStr(school['name'])),
                            for (final e in extra.entries) _row(Icons.info_outline_rounded, labels[e.key] ?? e.key, smStr(e.value)),
                          ])),
                          SmSectionTitle('Settings', sub: 'Appearance, alerts and security', trailing: SizedBox(key: _settingsKey, width: 1, height: 1)),
                          SmGlass(radius: 26, padding: const EdgeInsets.symmetric(vertical: 6), child: Column(children: [
                            ValueListenableBuilder<bool>(
                              valueListenable: AppTheme.dark,
                              builder: (_, dark, __) => _switch(dark ? Icons.dark_mode_rounded : Icons.light_mode_rounded, SM.violet, 'Dark mode', dark ? 'On — easier on the eyes at night' : 'Off — light appearance', dark, (v) => AppTheme.set(v)),
                            ),
                            _switch(Icons.notifications_active_rounded, SM.orange, 'Push notifications', 'Results, assignments and school alerts', _pushOn, _togglePush),
                            if (_pushOn) _tap(Icons.send_rounded, SM.cyan, 'Send a test notification', 'Check that this phone receives alerts', _testPush),
                            if (_bioAvail) _switch(Icons.fingerprint_rounded, SM.green, 'Fingerprint login', _bioOn ? 'On — sign in with your fingerprint' : 'Sign in without typing your password', _bioOn, _toggleBio),
                            if (_p['can_change_password'] == true) _tap(Icons.key_rounded, SM.blueLight, 'Change password', 'Use a strong password you do not share', _changePassword),
                          ])),
                          const SizedBox(height: 14),
                          SmGlass(radius: 22, padding: const EdgeInsets.all(16), child: Row(children: [
                            Container(width: 40, height: 40, padding: const EdgeInsets.all(6), decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle), child: const ClipOval(child: SmLogoImage())),
                            const SizedBox(width: 12),
                            const Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('SchoolsMirror', style: TextStyle(color: SM.text, fontWeight: FontWeight.w800)), Text('Version 1.0.0', style: TextStyle(color: SM.muted, fontSize: 12.5))])),
                          ])),
                          const SizedBox(height: 16),
                          SmButton(label: 'Log out', icon: Icons.logout_rounded, gradient: SM.rose2, glow: SM.rose, onTap: _confirmLogout),
                        ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _row(IconData i, String label, String value) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 10),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(i, size: 19, color: SM.orange),
          const SizedBox(width: 12),
          SizedBox(width: 78, child: Text(label, style: const TextStyle(color: SM.muted, fontSize: 13, fontWeight: FontWeight.w600))),
          Expanded(child: Text(value.isEmpty ? '—' : value, style: const TextStyle(color: SM.text, fontSize: 14, fontWeight: FontWeight.w700, height: 1.3))),
        ]),
      );

  Widget _switch(IconData i, Color c, String title, String sub, bool v, ValueChanged<bool> onChanged) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 8, 8, 8),
        child: Row(children: [
          Container(width: 42, height: 42, decoration: BoxDecoration(color: SM.a(c, .16), borderRadius: BorderRadius.circular(14), border: Border.all(color: SM.a(c, .45))), child: Icon(i, color: c, size: 21)),
          const SizedBox(width: 12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 14.5)), Text(sub, style: const TextStyle(color: SM.muted, fontSize: 12.5, height: 1.3))])),
          Switch(value: v, onChanged: onChanged, activeColor: c),
        ]),
      );

  Widget _tap(IconData i, Color c, String title, String sub, VoidCallback onTap) => SmPress(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          child: Row(children: [
            Container(width: 42, height: 42, decoration: BoxDecoration(color: SM.a(c, .16), borderRadius: BorderRadius.circular(14), border: Border.all(color: SM.a(c, .45))), child: Icon(i, color: c, size: 21)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(title, style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 14.5)), Text(sub, style: const TextStyle(color: SM.muted, fontSize: 12.5, height: 1.3))])),
            const Icon(Icons.chevron_right_rounded, color: SM.faint),
          ]),
        ),
      );
}
