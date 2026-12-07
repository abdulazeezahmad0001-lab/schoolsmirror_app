// flutter_attendance_screen.dart
// Mirrors student_attendance.php: choose a class and a date, mark every student Present / Absent / Late / Excused
// (with an optional remark), save, and export the register as a PDF.
// Roles: teacher (their classes), sub-admin and portal admin (all classes).
// API: https://schoolsmirror.com/flutter_attendance.php
// Needs: flutter_attendance_api.dart, flutter_result_common.dart (look + RAvatar), packages pdf + printing

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'flutter_attendance_api.dart';
import 'flutter_result_common.dart';

class FlutterAttendanceScreen extends StatefulWidget {
  final String? token;
  const FlutterAttendanceScreen({super.key, this.token});

  @override
  State<FlutterAttendanceScreen> createState() => _FlutterAttendanceScreenState();
}

class _FlutterAttendanceScreenState extends State<FlutterAttendanceScreen> {
  String? _token;
  bool _loading = true, _rosterLoading = false, _saving = false;
  String? _error;

  List<Map<String, dynamic>> _classes = [];
  int _classId = 0;
  DateTime _date = DateTime.now();

  List<Map<String, dynamic>> _students = [];
  Map<int, String> _saved = {}; // user_id -> "status|remarks" as last loaded / saved, to count unsaved changes
  String _className = '', _schoolName = '', _teacherName = '';
  int _markedCount = 0;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    _init();
  }

  Future<void> _init() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = await atToken(widget.token);
      _token = t;
      final r = await AtApi.call(t, 'classes');
      if (r['success'] != true) throw Exception(r['message'] ?? 'Could not load your classes');
      final classes = atMaps(atMap(r['data'])['classes']);
      if (!mounted) return;
      setState(() {
        _classes = classes;
        _classId = classes.isNotEmpty ? atInt(classes.first['class_id']) : 0;
        _loading = false;
      });
      if (_classId > 0) await _loadRoster();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e'.replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  String _key(Map<String, dynamic> s) => '${s['status']}|${s['remarks']}';

  int get _dirty => _students.where((s) => _saved[atInt(s['user_id'])] != _key(s)).length;

  Map<String, int> get _summary {
    final m = {for (final s in atStatuses) s: 0};
    for (final s in _students) {
      final st = atStr(s['status']);
      if (m.containsKey(st)) m[st] = m[st]! + 1;
    }
    return m;
  }

  Future<bool> _confirmDiscard() async {
    if (_dirty == 0) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: Text('You have $_dirty unsaved change${_dirty == 1 ? '' : 's'}.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), child: const Text('Discard')),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _loadRoster() async {
    if (_classId == 0) return;
    setState(() => _rosterLoading = true);
    final r = await AtApi.call(_token!, 'roster', {'class_id': '$_classId', 'date': atDateStr(_date)});
    if (!mounted) return;
    if (r['success'] != true) {
      setState(() {
        _rosterLoading = false;
        _loaded = false;
      });
      _toast('${r['message'] ?? 'Could not load the class'}', error: true);
      return;
    }
    final d = atMap(r['data']);
    final studs = atMaps(d['students']);
    setState(() {
      _students = studs;
      _saved = {for (final s in studs) atInt(s['user_id']): _key(s)};
      _className = atStr(d['class_name']);
      _schoolName = atStr(d['school_name']);
      _teacherName = atStr(d['teacher_name']);
      _markedCount = atInt(d['marked_count']);
      _loaded = true;
      _rosterLoading = false;
    });
  }

  Future<void> _pickClass(int? v) async {
    if (v == null || v == _classId) return;
    if (!await _confirmDiscard()) return;
    setState(() => _classId = v);
    _loadRoster();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _date.isAfter(now) ? now : _date, firstDate: DateTime(now.year - 3), lastDate: now);
    if (d == null || atDateStr(d) == atDateStr(_date)) return;
    if (!await _confirmDiscard()) return;
    setState(() => _date = d);
    _loadRoster();
  }

  void _setStatus(Map<String, dynamic> s, String status) => setState(() => s['status'] = status);

  void _markAll(String status) => setState(() {
        for (final s in _students) {
          s['status'] = status;
        }
      });

  Future<void> _remark(Map<String, dynamic> s) async {
    final c = TextEditingController(text: atStr(s['remarks']));
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('Remark – ${s['fullname']}'),
        content: TextField(controller: c, maxLines: 3, maxLength: 255, autofocus: true, decoration: const InputDecoration(hintText: 'e.g. Sick, came late by bus…', border: OutlineInputBorder())),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
    c.dispose();
    if (v != null) setState(() => s['remarks'] = v);
  }

  Future<void> _save() async {
    if (_saving || _students.isEmpty) return;
    setState(() => _saving = true);
    final entries = [
      for (final s in _students) {'user_id': atInt(s['user_id']), 'status': atStr(s['status']), 'remarks': atStr(s['remarks'])},
    ];
    final r = await AtApi.call(_token!, 'save', {'class_id': '$_classId', 'date': atDateStr(_date), 'entries': jsonEncode(entries)});
    if (!mounted) return;
    setState(() => _saving = false);
    _toast('${r['message'] ?? ''}', error: r['success'] != true);
    if (r['success'] == true) {
      setState(() {
        _saved = {for (final s in _students) atInt(s['user_id']): _key(s)};
        _markedCount = _students.length;
      });
    }
  }

  void _toast(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : kRGreen, behavior: SnackBarBehavior.floating));
  }

  // ───────────────────────────── PDF ─────────────────────────────
  Future<void> _exportPdf() async {
    if (_students.isEmpty) return;
    try {
      final sum = _summary;
      final doc = pw.Document();
      final dark = PdfColor.fromHex('#2d3436');
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        build: (ctx) => [
          pw.Text(_schoolName.isEmpty ? 'School' : _schoolName, style: pw.TextStyle(fontSize: 19, fontWeight: pw.FontWeight.bold, color: dark)),
          pw.SizedBox(height: 2),
          pw.Text('Student Attendance Register', style: const pw.TextStyle(fontSize: 12.5)),
          pw.SizedBox(height: 10),
          pw.Text('Class: $_className      Date: ${atNiceDate(atDateStr(_date))}', style: const pw.TextStyle(fontSize: 10.5)),
          if (_teacherName.isNotEmpty) pw.Text('Marked by: $_teacherName', style: const pw.TextStyle(fontSize: 10.5)),
          pw.SizedBox(height: 4),
          pw.Text('Present ${sum['present']}   Absent ${sum['absent']}   Late ${sum['late']}   Excused ${sum['excused']}   Total ${_students.length}', style: pw.TextStyle(fontSize: 10.5, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(
            headers: ['#', 'Student', 'ID', 'Status', 'Remarks'],
            data: [
              for (var i = 0; i < _students.length; i++)
                ['${i + 1}', atStr(_students[i]['fullname']), atStr(_students[i]['idnumber']), atLabel(atStr(_students[i]['status'])), atStr(_students[i]['remarks'])],
            ],
            headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 10),
            headerDecoration: pw.BoxDecoration(color: dark),
            cellStyle: const pw.TextStyle(fontSize: 9.5),
            cellAlignments: {0: pw.Alignment.center},
            columnWidths: {0: const pw.FixedColumnWidth(26), 1: const pw.FlexColumnWidth(3), 2: const pw.FlexColumnWidth(1.6), 3: const pw.FlexColumnWidth(1.3), 4: const pw.FlexColumnWidth(2.4)},
            oddRowDecoration: pw.BoxDecoration(color: PdfColor.fromHex('#f8fafc')),
          ),
        ],
      ));
      final bytes = await doc.save();
      final name = 'Attendance_${_className}_${atDateStr(_date)}.pdf'.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
      await Printing.sharePdf(bytes: bytes, filename: name);
    } catch (e) {
      _toast('Could not create the PDF: $e', error: true);
    }
  }

  // ───────────────────────────── BUILD ─────────────────────────────
  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _dirty == 0,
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
            title: const Text('Student Attendance', style: TextStyle(fontWeight: FontWeight.w800)),
            actions: [
              IconButton(tooltip: 'Export PDF', icon: const Icon(Icons.picture_as_pdf), onPressed: _students.isEmpty ? null : _exportPdf),
              IconButton(tooltip: 'Reload', icon: const Icon(Icons.refresh), onPressed: _classId == 0 ? null : () async {
                if (await _confirmDiscard()) _loadRoster();
              }),
            ],
          ),
          bottomNavigationBar: _loaded && _students.isNotEmpty ? _saveBar() : null,
          body: _loading
              ? const Center(child: CircularProgressIndicator(color: kRPrimary))
              : _error != null
                  ? _errorBox()
                  : _body(),
        ),
      ),
    );
  }

  Widget _errorBox() => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.error_outline, color: Colors.red, size: 44),
            const SizedBox(height: 10),
            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
            const SizedBox(height: 14),
            ElevatedButton.icon(onPressed: _init, icon: const Icon(Icons.refresh), label: const Text('Retry')),
          ]),
        ),
      );

  Widget _saveBar() {
    final n = _dirty;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
        decoration: BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 12, offset: const Offset(0, -3))]),
        child: ElevatedButton.icon(
          onPressed: (_saving || (n == 0 && _markedCount > 0)) ? null : _save,
          style: ElevatedButton.styleFrom(backgroundColor: kRGreen, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save),
          label: Text(
            n == 0 && _markedCount > 0 ? 'Attendance saved' : (_markedCount == 0 ? 'Save attendance' : 'Save $n change${n == 1 ? '' : 's'}'),
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
        ),
      ),
    );
  }

  Widget _body() {
    if (_classes.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No classes with students were found for you.', textAlign: TextAlign.center, style: TextStyle(color: kRMuted))));
    }
    final sum = _summary;
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            DropdownButtonFormField<int>(
              value: _classId == 0 ? null : _classId,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Class', border: OutlineInputBorder()),
              items: [for (final c in _classes) DropdownMenuItem(value: atInt(c['class_id']), child: Text('${c['class_name']}  ·  ${c['student_count']} student${atInt(c['student_count']) == 1 ? '' : 's'}'))],
              onChanged: _pickClass,
            ),
            const SizedBox(height: 12),
            InkWell(
              onTap: _pickDate,
              borderRadius: BorderRadius.circular(8),
              child: InputDecorator(
                decoration: const InputDecoration(labelText: 'Date', border: OutlineInputBorder(), suffixIcon: Icon(Icons.calendar_today)),
                child: Text(atNiceDate(atDateStr(_date)), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ),
          ]),
        ),
        const SizedBox(height: 12),
        if (_rosterLoading)
          const Padding(padding: EdgeInsets.symmetric(vertical: 50), child: Center(child: CircularProgressIndicator(color: kRPrimary)))
        else if (_loaded) ...[
          if (_students.isEmpty)
            const Padding(padding: EdgeInsets.all(30), child: Center(child: Text('No students in this class.', style: TextStyle(color: kRMuted))))
          else ...[
            if (_markedCount == 0)
              Container(
                margin: const EdgeInsets.only(bottom: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: const Color(0xFFFFF4E0), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF39C12).withOpacity(0.5))),
                child: const Row(children: [
                  Icon(Icons.info_outline, color: Color(0xFFF39C12)),
                  SizedBox(width: 10),
                  Expanded(child: Text('Attendance has not been taken for this date. Everyone shows as absent until you mark them.', style: TextStyle(fontSize: 13))),
                ]),
              ),
            Row(children: [
              for (final st in atStatuses) ...[
                Expanded(child: _summaryCard(st, sum[st] ?? 0)),
                if (st != atStatuses.last) const SizedBox(width: 8),
              ],
            ]),
            const SizedBox(height: 10),
            Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${_students.length} students', style: const TextStyle(color: kRMuted, fontWeight: FontWeight.w700)),
              OutlinedButton.icon(onPressed: () => _markAll('present'), icon: const Icon(Icons.check_circle_outline, size: 16), label: const Text('All present')),
              OutlinedButton.icon(onPressed: () => _markAll('absent'), icon: const Icon(Icons.cancel_outlined, size: 16), label: const Text('All absent')),
            ]),
            const SizedBox(height: 10),
            for (var i = 0; i < _students.length; i++) _studentRow(_students[i], i),
          ],
        ],
      ],
    );
  }

  Widget _summaryCard(String status, int n) {
    final c = atColor(status);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10), border: Border(left: BorderSide(color: c, width: 4)), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 6, offset: const Offset(0, 2))]),
      child: Column(children: [
        Text('$n', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800, color: c)),
        Text(atLabel(status), style: const TextStyle(fontSize: 10.5, color: kRMuted, fontWeight: FontWeight.w700)),
      ]),
    );
  }

  Widget _studentRow(Map<String, dynamic> s, int i) {
    final status = atStr(s['status']);
    final remark = atStr(s['remarks']);
    final adm = atStr(s['admission_number']);
    final changed = _saved[atInt(s['user_id'])] != _key(s);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        border: Border(left: BorderSide(color: atColor(status), width: 4)),
        boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))],
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          SizedBox(width: 22, child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800, color: kRMuted, fontSize: 12.5))),
          RAvatar(name: atStr(s['fullname']), url: atStr(s['photo_url']), size: 40),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(atStr(s['fullname']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: kRText)),
              const SizedBox(height: 1),
              Text('ID: ${s['idnumber']}${adm.isEmpty ? '' : '  |  Adm: $adm'}${s['transferred'] == true ? '  |  Transferred' : ''}', style: const TextStyle(fontSize: 11.5, color: kRMuted)),
            ]),
          ),
          if (changed) const Padding(padding: EdgeInsets.only(right: 4), child: Icon(Icons.circle, size: 9, color: Color(0xFFF39C12))),
          IconButton(
            tooltip: 'Remark',
            visualDensity: VisualDensity.compact,
            onPressed: () => _remark(s),
            icon: Icon(remark.isEmpty ? Icons.edit_note : Icons.sticky_note_2, color: remark.isEmpty ? kRMuted : kRPrimary),
          ),
        ]),
        const SizedBox(height: 8),
        Row(children: [
          for (final st in atStatuses) ...[
            Expanded(child: _statusBtn(s, st)),
            if (st != atStatuses.last) const SizedBox(width: 6),
          ],
        ]),
        if (remark.isNotEmpty)
          Padding(padding: const EdgeInsets.only(top: 8), child: Text('Remark: $remark', style: const TextStyle(fontSize: 12, color: kRMuted, fontStyle: FontStyle.italic))),
      ]),
    );
  }

  Widget _statusBtn(Map<String, dynamic> s, String st) {
    final on = atStr(s['status']) == st;
    final c = atColor(st);
    return InkWell(
      onTap: () => _setStatus(s, st),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8),
        alignment: Alignment.center,
        decoration: BoxDecoration(color: on ? c : c.withOpacity(0.08), borderRadius: BorderRadius.circular(10), border: Border.all(color: on ? c : c.withOpacity(0.35))),
        child: Text(atLabel(st), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: on ? Colors.white : c)),
      ),
    );
  }
}
