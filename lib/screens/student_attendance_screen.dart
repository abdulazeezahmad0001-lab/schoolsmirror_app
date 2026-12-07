// student_attendance_screen.dart
// The student's own attendance: an attendance-rate ring, this month's present / absent / late / excused counts,
// and every day that was marked, with the teacher's remark. Switch month with the arrows.
// The last view is kept so it still opens offline.
// API: https://schoolsmirror.com/flutter_attendance.php (action my_attendance) — needs flutter_attendance_api.dart

import 'package:flutter/material.dart';
import 'flutter_attendance_api.dart';
import 'sm_ui.dart';
import 'student_api.dart' show StudentCache;

class StudentAttendanceScreen extends StatefulWidget {
  final String token;
  const StudentAttendanceScreen({super.key, required this.token});

  @override
  State<StudentAttendanceScreen> createState() => _StudentAttendanceScreenState();
}

class _StudentAttendanceScreenState extends State<StudentAttendanceScreen> {
  bool _loading = true, _offline = false;
  String? _error;
  Map<String, dynamic> _d = {};
  late DateTime _month = DateTime(DateTime.now().year, DateTime.now().month);

  String get _monthKey => '${_month.year}-${_month.month.toString().padLeft(2, '0')}';
  bool get _isCurrentMonth => _month.year == DateTime.now().year && _month.month == DateTime.now().month;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final key = 'attendance_$_monthKey';
    final r = await AtApi.call(widget.token, 'my_attendance', {'month': _monthKey});
    if (!mounted) return;
    if (r['success'] == true) {
      final d = atMap(r['data']);
      try {
        await StudentCache.put(key, d);
      } catch (_) {}
      setState(() {
        _d = d;
        _offline = false;
        _error = null;
        _loading = false;
      });
      return;
    }
    if (AtApi.isNet(r)) {
      dynamic c;
      try {
        c = await StudentCache.get(key);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _d = c is Map ? Map<String, dynamic>.from(c) : {};
        _offline = true;
        _error = c is Map ? null : 'No internet connection and nothing saved yet.';
        _loading = false;
      });
      return;
    }
    setState(() {
      _error = atStr(r['message']);
      _loading = false;
    });
  }

  void _shift(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    if (delta > 0 && next.isAfter(DateTime(DateTime.now().year, DateTime.now().month))) return;
    setState(() {
      _month = next;
      _loading = true;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SM.bg1,
      body: SmBackground(
        child: SafeArea(
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 16, 4),
              child: Row(children: [
                SmIconBtn(icon: Icons.arrow_back_rounded, onTap: () => Navigator.of(context).maybePop()),
                const SizedBox(width: 12),
                const Expanded(child: Text('My Attendance', style: TextStyle(color: SM.text, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4))),
                SmIconBtn(icon: Icons.refresh_rounded, onTap: () {
                  setState(() => _loading = true);
                  _load();
                }),
              ]),
            ),
            Expanded(child: _loading ? const Center(child: SmLogoLoader(size: 110, label: 'Loading attendance…')) : (_error != null ? _errorBox() : _content())),
          ]),
        ),
      ),
    );
  }

  Widget _errorBox() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: SmGlass(
            radius: 28,
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off_rounded, size: 50, color: SM.amber),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: SM.text, height: 1.4)),
              const SizedBox(height: 18),
              SmButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: () {
                setState(() => _loading = true);
                _load();
              }),
            ]),
          ),
        ),
      );

  Widget _content() {
    final month = atMap(_d['summary']);
    final overall = atMap(_d['overall']);
    final records = atMaps(_d['records']);
    final pctRaw = _d['percentage'];
    final pct = pctRaw is num ? pctRaw.toDouble() : null;
    final total = atInt(overall['total']);

    return RefreshIndicator(
      color: SM.orange,
      backgroundColor: SM.sheet,
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 40), physics: const AlwaysScrollableScrollPhysics(), children: [
        if (_offline)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: SM.a(SM.amber, .13), borderRadius: BorderRadius.circular(16), border: Border.all(color: SM.a(SM.amber, .45))),
            child: const Row(children: [Icon(Icons.wifi_off_rounded, color: SM.amber, size: 20), SizedBox(width: 10), Expanded(child: Text("You're offline — showing what was saved last time.", style: TextStyle(color: SM.text, fontSize: 13)))]),
          ),
        // overall rate
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4767C0), Color(0xFF2A3F86), Color(0xFF1B2A5E)]),
            border: Border.all(color: SM.a(Colors.white, .18)),
          ),
          child: Row(children: [
            SizedBox(
              width: 92,
              height: 92,
              child: Stack(alignment: Alignment.center, children: [
                SizedBox(width: 92, height: 92, child: CircularProgressIndicator(value: pct == null ? 0 : (pct / 100).clamp(0, 1), strokeWidth: 9, backgroundColor: SM.a(Colors.white, .15), color: SM.cyan, strokeCap: StrokeCap.round)),
                Text(pct == null ? '–' : '${pct.toStringAsFixed(pct == pct.roundToDouble() ? 0 : 1)}%', style: const TextStyle(color: Colors.white, fontSize: 21, fontWeight: FontWeight.w800)),
              ]),
            ),
            const SizedBox(width: 18),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('Attendance rate', style: TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 4),
                Text(total == 0 ? 'No attendance has been marked yet.' : 'Present or late on ${atInt(overall['present']) + atInt(overall['late'])} of $total marked days.', style: TextStyle(color: SM.a(Colors.white, .8), fontSize: 12.5, height: 1.35)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        // month switcher
        Row(children: [
          SmIconBtn(icon: Icons.chevron_left_rounded, onTap: () => _shift(-1)),
          Expanded(child: Center(child: Text('${atMonthNames[_month.month - 1]} ${_month.year}', style: const TextStyle(color: SM.text, fontSize: 17, fontWeight: FontWeight.w800)))),
          SmIconBtn(icon: Icons.chevron_right_rounded, color: _isCurrentMonth ? SM.faint : null, onTap: _isCurrentMonth ? null : () => _shift(1)),
        ]),
        const SizedBox(height: 12),
        Row(children: [
          for (final st in atStatuses) ...[
            Expanded(child: _stat(st, atInt(month[st]))),
            if (st != atStatuses.last) const SizedBox(width: 8),
          ],
        ]),
        const SizedBox(height: 16),
        if (records.isEmpty)
          const SmGlass(
            radius: 24,
            padding: EdgeInsets.all(30),
            child: Column(children: [
              Icon(Icons.event_note_rounded, size: 44, color: SM.faint),
              SizedBox(height: 10),
              Text('Nothing was marked this month.', textAlign: TextAlign.center, style: TextStyle(color: SM.muted, fontWeight: FontWeight.w700)),
            ]),
          )
        else
          for (final r in records) _day(r),
      ]),
    );
  }

  Widget _stat(String status, int n) {
    final c = atColor(status);
    return SmGlass(
      radius: 20,
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(children: [
        Text('$n', style: TextStyle(color: c, fontSize: 22, fontWeight: FontWeight.w800)),
        const SizedBox(height: 2),
        Text(atLabel(status), style: const TextStyle(color: SM.muted, fontSize: 10.5, fontWeight: FontWeight.w700)),
      ]),
    );
  }

  Widget _day(Map<String, dynamic> r) {
    final st = atStr(r['status']);
    final c = atColor(st);
    final remark = atStr(r['remarks']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SmGlass(
        radius: 20,
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(width: 6, height: 40, decoration: BoxDecoration(color: c, borderRadius: BorderRadius.circular(4))),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(atNiceDate(atStr(r['date'])), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 14.5)),
              if (atStr(r['class_name']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(atStr(r['class_name']), style: const TextStyle(color: SM.muted, fontSize: 12))),
              if (remark.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(remark, style: const TextStyle(color: SM.muted, fontSize: 12.5, height: 1.3))),
            ]),
          ),
          const SizedBox(width: 8),
          SmPill(atLabel(st), color: c),
        ]),
      ),
    );
  }
}
