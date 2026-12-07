// flutter_term_attendance_screen.dart
// "Fill in attendance" (mirrors Fill_in_attendance.php): the term attendance sheet printed on each result.
// Choose session, term and class, enter how many times the school opened, then for each student the days
// present (and optionally days in form). The percentage and rating are worked out for you:
//   under 50 poor · 50–74 average · 75–89 good · 90 and above excellent.
// Roles: portal admin, sub-admin, teacher.
// API: https://schoolsmirror.com/flutter_term_attendance.php — needs flutter_result_common.dart (look + RAvatar)

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../api/api_client.dart';
import 'flutter_result_common.dart';

const List<String> _taUrls = [
  'https://schoolsmirror.com/flutter_term_attendance',
  'https://schoolsmirror.com/flutter_term_attendance.php',
];
int _taIdx = 0;

Future<Map<String, dynamic>> _taCall(String token, String action, [Map<String, String> fields = const {}]) async {
  final params = {'token': token, 'action': action, ...fields};
  final query = {'token': token, 'action': action, for (final e in fields.entries) if (e.key != 'entries') e.key: e.value};
  for (var attempt = 0; attempt < _taUrls.length; attempt++) {
    try {
      final res = await http.post(Uri.parse(_taUrls[_taIdx]).replace(queryParameters: query), headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8'}, body: params).timeout(const Duration(seconds: 40));
      final d = jsonDecode(res.body);
      if (d is Map) return Map<String, dynamic>.from(d);
      throw const FormatException('Unexpected server response');
    } catch (_) {
      if (_taIdx < _taUrls.length - 1) {
        _taIdx++;
        continue;
      }
      return {'success': false, 'message': 'Network error. Check your connection and try again.'};
    }
  }
  return {'success': false, 'message': 'Network error. Check your connection and try again.'};
}

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _ms(dynamic v) => v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : <Map<String, dynamic>>[];
int _i(dynamic v) => v is num ? v.toInt() : (int.tryParse('${v ?? ''}') ?? 0);
String _s(dynamic v) => v == null ? '' : '$v';

class FlutterTermAttendanceScreen extends StatefulWidget {
  final String? token;
  const FlutterTermAttendanceScreen({super.key, this.token});

  @override
  State<FlutterTermAttendanceScreen> createState() => _FlutterTermAttendanceScreenState();
}

class _FlutterTermAttendanceScreenState extends State<FlutterTermAttendanceScreen> {
  String? _token;
  bool _loading = true, _studentsLoading = false, _saving = false, _loaded = false;
  String? _error;

  List<Map<String, dynamic>> _sessions = [], _terms = [], _classes = [], _depts = [];
  int _sessionId = 0, _termId = 0, _classId = 0, _deptId = 0;

  List<Map<String, dynamic>> _students = [];
  final Map<int, TextEditingController> _present = {}, _inForm = {};
  final Map<int, String> _original = {};
  final _opened = TextEditingController();
  String _className = '';

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _disposeRows();
    _opened.dispose();
    super.dispose();
  }

  void _disposeRows() {
    for (final c in [..._present.values, ..._inForm.values]) {
      c.dispose();
    }
    _present.clear();
    _inForm.clear();
  }

  void _toast(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : kRGreen, behavior: SnackBarBehavior.floating));
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      if (widget.token != null && widget.token!.isNotEmpty) {
        _token = widget.token;
      } else {
        await ApiClient.loadToken();
        _token = ApiClient.token;
      }
      if (_token == null || _token!.isEmpty) throw Exception('Session expired. Please log in again.');
      final r = await _taCall(_token!, 'options');
      if (r['success'] != true) throw Exception(r['message'] ?? 'Could not load the options');
      final d = _m(r['data']);
      if (!mounted) return;
      setState(() {
        _sessions = _ms(d['sessions']);
        _terms = _ms(d['terms']);
        _classes = _ms(d['classes']);
        _depts = _ms(d['departments']);
        if (_sessionId == 0 && _sessions.isNotEmpty) _sessionId = _i(_sessions.first['id']);
        if (_termId == 0 && _terms.isNotEmpty) _termId = _i(_terms.first['id']);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e'.replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  String _sig(int id) => '${_present[id]?.text.trim()}|${_inForm[id]?.text.trim()}|${_opened.text.trim()}';

  int get _dirty => _students.where((s) => _original[_i(s['user_id'])] != _sig(_i(s['user_id']))).length;

  Future<bool> _confirmDiscard() async {
    if (!_loaded || _dirty == 0) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('You have unsaved attendance figures.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), child: const Text('Discard')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _loadStudents() async {
    if (_sessionId == 0 || _termId == 0 || _classId == 0) {
      _toast('Choose a session, term and class.', error: true);
      return;
    }
    if (!await _confirmDiscard()) return;
    setState(() => _studentsLoading = true);
    final r = await _taCall(_token!, 'students', {'session_id': '$_sessionId', 'term_id': '$_termId', 'class_id': '$_classId', if (_deptId > 0) 'department_id': '$_deptId'});
    if (!mounted) return;
    if (r['success'] != true) {
      setState(() => _studentsLoading = false);
      _toast('${r['message'] ?? 'Could not load students'}', error: true);
      return;
    }
    final d = _m(r['data']);
    final studs = _ms(d['students']);
    _disposeRows();
    for (final s in studs) {
      final id = _i(s['user_id']);
      _present[id] = TextEditingController(text: s['no_of_attendance'] == null ? '' : '${s['no_of_attendance']}');
      _inForm[id] = TextEditingController(text: s['no_in_form'] == null ? '' : '${s['no_in_form']}');
    }
    final opened = _i(d['school_opened']);
    _opened.text = opened > 0 ? '$opened' : '';
    setState(() {
      _students = studs;
      _className = _s(d['class_name']);
      for (final s in studs) {
        _original[_i(s['user_id'])] = _sig(_i(s['user_id']));
      }
      _loaded = true;
      _studentsLoading = false;
    });
  }

  double? _pct(int id) {
    final o = int.tryParse(_opened.text.trim()) ?? 0, p = int.tryParse(_present[id]?.text.trim() ?? '') ?? 0;
    if (o <= 0 || p <= 0) return null;
    return p * 100 / o;
  }

  (String, Color) _rating(double pct) {
    if (pct < 50) return ('Poor', const Color(0xFFE74C3C));
    if (pct < 75) return ('Average', const Color(0xFFF39C12));
    if (pct >= 90) return ('Excellent', const Color(0xFF00B894));
    return ('Good', const Color(0xFF3498DB));
  }

  Future<void> _save() async {
    final opened = int.tryParse(_opened.text.trim()) ?? 0;
    if (opened <= 0) {
      _toast('Enter how many times the school opened.', error: true);
      return;
    }
    final entries = <Map<String, dynamic>>[];
    for (final s in _students) {
      final id = _i(s['user_id']);
      final p = int.tryParse(_present[id]!.text.trim()) ?? 0;
      if (p <= 0) continue;
      if (p > opened) {
        _toast('${s['fullname']}: days present (${p}) is more than the times the school opened ($opened).', error: true);
        return;
      }
      entries.add({'user_id': id, 'no_in_form': int.tryParse(_inForm[id]!.text.trim()) ?? 0, 'no_of_attendance': p, 'no_of_time_school_opened': opened});
    }
    if (entries.isEmpty) {
      _toast('Enter the days present for at least one student.', error: true);
      return;
    }
    setState(() => _saving = true);
    final r = await _taCall(_token!, 'save', {'session_id': '$_sessionId', 'term_id': '$_termId', 'entries': jsonEncode(entries)});
    if (!mounted) return;
    setState(() => _saving = false);
    _toast('${r['message'] ?? ''}', error: r['success'] != true);
    if (r['success'] == true) {
      setState(() {
        for (final s in _students) {
          _original[_i(s['user_id'])] = _sig(_i(s['user_id']));
        }
      });
    }
  }

  void _fillFull() {
    final o = int.tryParse(_opened.text.trim()) ?? 0;
    if (o <= 0) {
      _toast('Enter how many times the school opened first.', error: true);
      return;
    }
    setState(() {
      for (final c in _present.values) {
        c.text = '$o';
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_loaded || _dirty == 0,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _confirmDiscard() && mounted) Navigator.of(context).pop();
      },
      child: Theme(
        data: resultLightTheme(),
        child: Scaffold(
          backgroundColor: kRBg,
          appBar: AppBar(
            elevation: 0,
            foregroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            flexibleSpace: Container(decoration: const BoxDecoration(gradient: kRPurpleGradient)),
            title: const Text('Fill Attendance', style: TextStyle(fontWeight: FontWeight.w800)),
            actions: [IconButton(tooltip: 'Everyone present every day', icon: const Icon(Icons.done_all), onPressed: _loaded ? _fillFull : null)],
          ),
          bottomNavigationBar: _loaded && _students.isNotEmpty ? _saveBar() : null,
          body: _loading
              ? const Center(child: CircularProgressIndicator(color: kRPrimary))
              : _error != null
                  ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.error_outline, color: Colors.red, size: 44),
                      const SizedBox(height: 10),
                      Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                      const SizedBox(height: 14),
                      ElevatedButton.icon(onPressed: _init, icon: const Icon(Icons.refresh), label: const Text('Retry')),
                    ])))
                  : _body(),
        ),
      ),
    );
  }

  Widget _saveBar() {
    final n = _dirty;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 12, offset: const Offset(0, -3))]),
        child: ElevatedButton.icon(
          onPressed: (_saving || n == 0) ? null : _save,
          style: ElevatedButton.styleFrom(backgroundColor: kRGreen, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save),
          label: Text(n == 0 ? 'Nothing to save' : 'Save attendance ($n changed)', style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ),
    );
  }

  Widget _body() {
    DropdownMenuItem<int> item(Map<String, dynamic> x, {bool count = false}) => DropdownMenuItem(value: _i(x['id']), child: Text('${x['name']}${count ? '  ·  ${x['student_count']}' : ''}', overflow: TextOverflow.ellipsis));
    return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 30), children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: DropdownButtonFormField<int>(value: _sessionId == 0 ? null : _sessionId, isExpanded: true, decoration: const InputDecoration(labelText: 'Session', border: OutlineInputBorder()), items: _sessions.map(item).toList(), onChanged: (v) => setState(() => _sessionId = v ?? 0))),
            const SizedBox(width: 10),
            Expanded(child: DropdownButtonFormField<int>(value: _termId == 0 ? null : _termId, isExpanded: true, decoration: const InputDecoration(labelText: 'Term', border: OutlineInputBorder()), items: _terms.map(item).toList(), onChanged: (v) => setState(() => _termId = v ?? 0))),
          ]),
          const SizedBox(height: 10),
          DropdownButtonFormField<int>(value: _classId == 0 ? null : _classId, isExpanded: true, decoration: const InputDecoration(labelText: 'Class', border: OutlineInputBorder()), items: _classes.map((c) => item(c, count: true)).toList(), onChanged: (v) => setState(() => _classId = v ?? 0)),
          if (_depts.isNotEmpty) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<int>(value: _deptId, isExpanded: true, decoration: const InputDecoration(labelText: 'Department (optional)', border: OutlineInputBorder()), items: [const DropdownMenuItem(value: 0, child: Text('All departments')), ..._depts.map(item)], onChanged: (v) => setState(() => _deptId = v ?? 0)),
          ],
          const SizedBox(height: 12),
          ElevatedButton.icon(
            onPressed: _studentsLoading ? null : _loadStudents,
            style: ElevatedButton.styleFrom(backgroundColor: kRPrimary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            icon: _studentsLoading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.search),
            label: const Text('Load students', style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ]),
      ),
      if (_loaded) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFFF0F4FF), borderRadius: BorderRadius.circular(12), border: Border.all(color: kRPrimary.withOpacity(0.3))),
          child: Row(children: [
            const Icon(Icons.school, color: kRPrimary),
            const SizedBox(width: 10),
            Expanded(child: Text('$_className  ·  ${_students.length} student${_students.length == 1 ? '' : 's'}', style: const TextStyle(fontWeight: FontWeight.w800, color: kRText))),
            SizedBox(
              width: 120,
              child: TextField(
                controller: _opened,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(labelText: 'Times school opened', isDense: true, border: OutlineInputBorder(), filled: true, fillColor: Colors.white),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 10),
        if (_students.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No students found for this selection.', style: TextStyle(color: kRMuted)))),
        for (var i = 0; i < _students.length; i++) _row(_students[i], i),
      ],
    ]);
  }

  Widget _row(Map<String, dynamic> s, int i) {
    final id = _i(s['user_id']);
    final pct = _pct(id);
    final over = (int.tryParse(_present[id]!.text.trim()) ?? 0) > (int.tryParse(_opened.text.trim()) ?? 0) && (int.tryParse(_opened.text.trim()) ?? 0) > 0;
    final r = pct == null ? null : _rating(pct);
    final changed = _original[id] != _sig(id);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border(left: BorderSide(color: r?.$2 ?? Colors.grey.shade300, width: 4)), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SizedBox(width: 22, child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800, color: kRMuted, fontSize: 12.5))),
          RAvatar(name: _s(s['fullname']), url: _s(s['photo_url']), size: 38),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(_s(s['fullname']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: kRText)),
            Text('ID: ${s['idnumber']}${s['transferred'] == true ? '  |  Transferred' : ''}', style: const TextStyle(fontSize: 11.5, color: kRMuted)),
          ])),
          if (changed) const Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.circle, size: 9, color: Color(0xFFF39C12))),
          if (r != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: r.$2.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
              child: Text('${pct!.toStringAsFixed(pct == pct.roundToDouble() ? 0 : 1)}% · ${r.$1}', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: r.$2)),
            ),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: TextField(controller: _inForm[id], keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: const InputDecoration(labelText: 'Days in form', isDense: true, border: OutlineInputBorder()))),
          const SizedBox(width: 10),
          Expanded(child: TextField(controller: _present[id], keyboardType: TextInputType.number, onChanged: (_) => setState(() {}), decoration: InputDecoration(labelText: 'Days present', isDense: true, border: const OutlineInputBorder(), errorText: over ? 'More than opened' : null))),
        ]),
      ]),
    );
  }
}
