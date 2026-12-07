// student_timetable_screen.dart
// Mirrors student_timetable.php: the student's CURRENT class timetable (a promoted student sees the new class),
// only lessons the school has shared with students. Today is highlighted, the lesson running now is marked,
// and the last timetable is kept so it still opens offline.
// API: https://schoolsmirror.com/flutter_timetable.php  (action my_timetable)  — needs flutter_timetable_api.dart

import 'package:flutter/material.dart';
import 'flutter_timetable_api.dart';
import 'sm_ui.dart';
import 'student_api.dart' show StudentCache;

class StudentTimetableScreen extends StatefulWidget {
  final String token;
  const StudentTimetableScreen({super.key, required this.token});

  @override
  State<StudentTimetableScreen> createState() => _StudentTimetableScreenState();
}

class _StudentTimetableScreenState extends State<StudentTimetableScreen> {
  static const _cacheKey = 'timetable';
  bool _loading = true, _offline = false;
  String? _error;
  Map<String, dynamic> _d = {};
  int _day = ttTodayIndex();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await TtApi.call(widget.token, 'my_timetable');
    if (!mounted) return;
    if (r['success'] == true) {
      final d = ttMap(r['data']);
      try {
        await StudentCache.put(_cacheKey, d);
      } catch (_) {}
      setState(() {
        _d = d;
        _offline = false;
        _error = null;
        _loading = false;
      });
      return;
    }
    if (TtApi.isNet(r)) {
      dynamic c;
      try {
        c = await StudentCache.get(_cacheKey);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        if (c is Map) _d = Map<String, dynamic>.from(c);
        _offline = true;
        _error = c is Map ? null : 'No internet connection and nothing saved yet.';
        _loading = false;
      });
      return;
    }
    setState(() {
      _error = ttStr(r['message']);
      _loading = false;
    });
  }

  List<Map<String, dynamic>> get _entries => ttMaps(_d['entries']);
  List<Map<String, dynamic>> _forDay(int i) => _entries.where((e) => e['day'] == ttDays[i]).toList();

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
                const Expanded(child: Text('My Timetable', style: TextStyle(color: SM.text, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4))),
                SmIconBtn(icon: Icons.refresh_rounded, onTap: () {
                  setState(() => _loading = true);
                  _load();
                }),
              ]),
            ),
            Expanded(child: _loading ? const Center(child: SmLogoLoader(size: 110, label: 'Loading timetable…')) : (_error != null ? _errorBox() : _content())),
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
    final today = ttTodayIndex();
    final isSunday = DateTime.now().weekday == DateTime.sunday;
    final className = ttStr(_d['class_name']);
    final from = ttStr(_d['original_class_name']);
    final day = _forDay(_day);
    final nowMin = DateTime.now().hour * 60 + DateTime.now().minute;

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
        // class banner
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4767C0), Color(0xFF2A3F86), Color(0xFF1B2A5E)]),
            border: Border.all(color: SM.a(Colors.white, .18)),
          ),
          child: Row(children: [
            Container(width: 52, height: 52, decoration: BoxDecoration(color: SM.a(Colors.white, .2), borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.calendar_month_rounded, color: Colors.white, size: 28)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(className, style: const TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text('${_entries.length} lesson${_entries.length == 1 ? '' : 's'} this week', style: TextStyle(color: SM.a(Colors.white, .8), fontSize: 13)),
                if (from.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: SmPill('Promoted from $from', color: SM.amber, icon: Icons.trending_up_rounded)),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 14),
        // day tabs
        SizedBox(
          height: 58,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: ttDays.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, i) {
              final on = _day == i;
              final n = _forDay(i).length;
              return SmPress(
                onTap: () => setState(() => _day = i),
                child: Container(
                  width: 66,
                  decoration: BoxDecoration(gradient: on ? SM.hot : null, color: on ? null : SM.a(Colors.white, .06), borderRadius: BorderRadius.circular(18), border: Border.all(color: on ? Colors.transparent : SM.glassLine)),
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                    Text(ttDays[i].substring(0, 3), style: TextStyle(color: on ? Colors.white : SM.text, fontWeight: FontWeight.w800, fontSize: 14)),
                    const SizedBox(height: 2),
                    Text(i == today && !isSunday ? 'Today' : (n > 0 ? '$n' : '–'), style: TextStyle(color: on ? Colors.white70 : SM.muted, fontSize: 10.5, fontWeight: FontWeight.w700)),
                  ]),
                ),
              );
            },
          ),
        ),
        const SizedBox(height: 14),
        if (day.isEmpty)
          SmGlass(
            radius: 24,
            padding: const EdgeInsets.all(30),
            child: Column(children: [
              const Icon(Icons.event_available_rounded, size: 44, color: SM.faint),
              const SizedBox(height: 10),
              Text(_entries.isEmpty ? 'No timetable has been shared for your class yet.' : 'No lessons on ${ttDays[_day]}.', textAlign: TextAlign.center, style: const TextStyle(color: SM.muted, fontWeight: FontWeight.w700)),
            ]),
          )
        else
          for (final e in day) _lesson(e, live: _day == today && !isSunday, nowMin: nowMin),
      ]),
    );
  }

  Widget _lesson(Map<String, dynamic> e, {required bool live, required int nowMin}) {
    final c = ttColor(e['color'], SM.blueLight);
    final s = ttMinutes(ttStr(e['start'])), en = ttMinutes(ttStr(e['end']));
    final running = live && nowMin >= s && nowMin < en;
    final subject = ttStr(e['subject']).isEmpty ? 'Lesson' : ttStr(e['subject']);
    final meta = [if (ttStr(e['teacher']).isNotEmpty) ttStr(e['teacher']), if (ttStr(e['room']).isNotEmpty) 'Room ${e['room']}'].join('  ·  ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SmGlass(
        radius: 22,
        padding: EdgeInsets.zero,
        border: running ? c : null,
        child: IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Container(width: 6, decoration: BoxDecoration(color: c, borderRadius: const BorderRadius.horizontal(left: Radius.circular(22)))),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(child: Text('${e['start_label']} – ${e['end_label']}', style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12.5))),
                    if (running) const SmPill('Now', color: SM.cyan, icon: Icons.play_arrow_rounded, filled: true),
                  ]),
                  const SizedBox(height: 4),
                  Text(subject, style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 16.5)),
                  if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(meta, style: const TextStyle(color: SM.muted, fontSize: 12.5))),
                  if (ttStr(e['notes']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text('${e['notes']}', style: const TextStyle(color: SM.muted, fontSize: 12.5, height: 1.35))),
                ]),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}
