// flutter_download_results_screen.dart
// Mirrors view_class_results.php: choose Class, Session and Term, load the students, then open one result
// (PDF / Reveal) or "Download All as PDF". Class Results needs an active access plan (term or session);
// the plan can be bought here with Flutterwave and is verified in-app.
// API: https://schoolsmirror.com/flutter_result_tools.php
// Needs: flutter_result_tools_api.dart, flutter_result_common.dart, flutter_all_results_screen.dart, flutter_result_card_screen.dart

import 'package:flutter/material.dart';
import 'flutter_result_common.dart';
import 'flutter_result_tools_api.dart';
import 'flutter_all_results_screen.dart';
import 'flutter_select_template_screen.dart';
import 'flutter_student_result_pdf_screen.dart';

class FlutterDownloadResultsScreen extends StatefulWidget {
  final String? token;
  const FlutterDownloadResultsScreen({super.key, this.token});

  @override
  State<FlutterDownloadResultsScreen> createState() => _FlutterDownloadResultsScreenState();
}

class _FlutterDownloadResultsScreenState extends State<FlutterDownloadResultsScreen> {
  String? _token;
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _classes = [], _sessions = [], _terms = [];
  Map<String, dynamic> _plan = {};
  int? _classId, _sessionId, _termId;

  bool _studentsLoading = false;
  bool _loaded = false;
  List<Map<String, dynamic>> _students = [];
  int _finalized = 0;
  String _className = '', _sessionName = '', _termName = '';
  bool _paying = false;
  ResultTemplateInfo? _template; // the template students of this class will see

  bool get _locked => _plan['gate_enabled'] == true && _plan['active'] != true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = await toolsToken(widget.token);
      _token = t;
      final r = await Future.wait([ToolsApi.call(t, 'options'), ToolsApi.call(t, 'plan_status')]);
      for (final x in r) {
        if (x['success'] != true) throw Exception(x['message'] ?? 'Failed to load');
      }
      final opt = toolsMap(r[0]['data']);
      if (!mounted) return;
      setState(() {
        _classes = toolsMaps(opt['classes']);
        _sessions = toolsMaps(opt['sessions']);
        _terms = toolsMaps(opt['terms']);
        _plan = toolsMap(r[1]['data']);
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

  Future<void> _reloadPlan() async {
    final r = await ToolsApi.call(_token!, 'plan_status');
    if (mounted && r['success'] == true) setState(() => _plan = toolsMap(r['data']));
  }

  Future<void> _loadStudents() async {
    if (_classId == null || _sessionId == null || _termId == null) {
      toolsToast(context, 'Please choose a class, session and term.', error: true);
      return;
    }
    setState(() => _studentsLoading = true);
    final r = await ToolsApi.call(_token!, 'result_students', {'class_id': '$_classId', 'session_id': '$_sessionId', 'term_id': '$_termId'});
    if (!mounted) return;
    if (r['success'] != true) {
      setState(() => _studentsLoading = false);
      toolsToast(context, '${r['message'] ?? 'Could not load students'}', error: true);
      if (toolsMap(r['data'])['locked'] == true) _reloadPlan();
      return;
    }
    final d = toolsMap(r['data']);
    setState(() {
      _students = toolsMaps(d['students']);
      _finalized = toolsInt(d['finalized_total']);
      _className = '${d['class_name']}';
      _sessionName = '${d['session_name']}';
      _termName = '${d['term_name']}';
      _loaded = true;
      _studentsLoading = false;
    });
    _loadTemplate();
  }

  Future<void> _loadTemplate() async {
    if (_classId == null || _sessionId == null || _termId == null) return;
    final t = await ToolsTemplateApi.forClass(_token!, _classId!, _sessionId!, _termId!);
    if (mounted) setState(() => _template = t);
  }

  Future<void> _changeTemplate() async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => FlutterSelectTemplateScreen(token: _token)));
    if (mounted) _loadTemplate();
  }

  /// which template the students of this class / session / term see (same rule as the website)
  Widget _templateBanner() {
    final t = _template;
    if (t == null) return const SizedBox.shrink();
    final dots = ['primary_color', 'secondary_color', 'accent_color', 'background'];
    final sub = t.source == 'class_assignment'
        ? 'Assigned to this class'
        : (t.source == 'school_default' ? 'School default template' : 'No template assigned – default layout');
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: kRPrimary.withOpacity(0.25))),
      child: Row(children: [
        const Icon(Icons.palette_outlined, color: kRPrimary),
        const SizedBox(width: 10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Result template: ${t.name}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14, color: kRText)),
            const SizedBox(height: 2),
            Text(sub, style: const TextStyle(fontSize: 12, color: kRMuted)),
            const SizedBox(height: 6),
            Row(children: [
              for (final k in dots)
                Container(
                  width: 18,
                  height: 18,
                  margin: const EdgeInsets.only(right: 6),
                  decoration: BoxDecoration(color: t.color(k, Colors.grey.shade300), shape: BoxShape.circle, border: Border.all(color: Colors.black12)),
                ),
            ]),
          ]),
        ),
        TextButton(onPressed: _changeTemplate, child: const Text('Change')),
      ]),
    );
  }

  Future<void> _buyPlan(String type) async {
    if (_paying) return;
    setState(() => _paying = true);
    final r = await ToolsApi.call(_token!, 'start_plan_payment', {'plan_type': type});
    if (!mounted) return;
    if (r['success'] != true) {
      setState(() => _paying = false);
      toolsToast(context, '${r['message'] ?? 'Could not start payment'}', error: true);
      return;
    }
    final d = toolsMap(r['data']);
    final msg = await toolsPayAndVerify(context, _token!, '${d['payment_url']}', '${d['tx_ref']}', title: 'Pay ${toolsNaira(toolsDouble(d['amount']))}');
    if (!mounted) return;
    setState(() => _paying = false);
    if (msg != null) {
      toolsToast(context, msg);
      await _reloadPlan();
    }
  }

  void _openAll() {
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => FlutterAllResultsScreen(
        token: _token,
        sessionId: _sessionId!,
        termId: _termId!,
        classId: _classId!,
        sessionName: _sessionName,
        termName: _termName,
        className: _className,
      ),
    ));
  }

  void _openOne(Map<String, dynamic> s) {
    if (s['finalized'] != true) {
      toolsToast(context, '${s['fullname']} has no finalized result for this term yet.', error: true);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(
      // the result drawn with the template the admin chose (the website's own design); the classic card is in its menu
      builder: (_) => FlutterStudentResultPdfScreen(
        token: _token,
        idnumber: '${s['idnumber']}',
        sessionId: _sessionId!,
        termId: _termId!,
        classId: _classId!,
        studentName: '${s['fullname']}',
      ),
    ));
  }

  // ───────────────────────────── BUILD ─────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Theme(
      data: resultLightTheme(),
      child: Scaffold(
        backgroundColor: kRBg,
        appBar: AppBar(
          elevation: 0,
          foregroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          flexibleSpace: Container(decoration: const BoxDecoration(gradient: kRPurpleGradient)),
          title: const Text('Download Results', style: TextStyle(fontWeight: FontWeight.w800)),
          actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load)],
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: kRPrimary))
            : _error != null
                ? _errorBox()
                : _body(),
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
            ElevatedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Retry')),
          ]),
        ),
      );

  Widget _body() {
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 40),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(gradient: kRPurpleGradient, borderRadius: BorderRadius.circular(12)),
            child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Class Results', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800)),
              SizedBox(height: 4),
              Text('Choose a class, session and term to view or download results.', style: TextStyle(color: Colors.white70)),
            ]),
          ),
          const SizedBox(height: 12),
          _planCard(),
          const SizedBox(height: 12),
          _selector(),
          if (_loaded) ...[const SizedBox(height: 14), ..._studentList()],
        ],
      ),
    );
  }

  Widget _planCard() {
    if (_plan['gate_enabled'] != true) return const SizedBox.shrink();
    if (!_locked) {
      final exp = '${_plan['expiry_date'] ?? ''}';
      return Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: kRGreen.withOpacity(0.12), borderRadius: BorderRadius.circular(12), border: Border.all(color: kRGreen.withOpacity(0.4))),
        child: Row(children: [
          const Icon(Icons.verified, color: kRGreen),
          const SizedBox(width: 10),
          Expanded(child: Text('Result access active${exp.isEmpty ? '' : ' until $exp'}', style: const TextStyle(fontWeight: FontWeight.w700, color: kRText))),
        ]),
      );
    }
    final desc = '${_plan['description'] ?? ''}';
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFE67E22).withOpacity(0.5)), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const Row(children: [
          Icon(Icons.lock_outline, color: Color(0xFFE67E22)),
          SizedBox(width: 8),
          Expanded(child: Text('Result access needed', style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kRText))),
        ]),
        if (desc.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(desc, style: const TextStyle(color: kRMuted, fontSize: 13))),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(child: _planButton('Per Term', toolsDouble(_plan['term_price']), 'term', false)),
          const SizedBox(width: 10),
          Expanded(child: _planButton('Full Session', toolsDouble(_plan['session_price']), 'session', true)),
        ]),
      ]),
    );
  }

  Widget _planButton(String title, double price, String type, bool best) {
    return OutlinedButton(
      onPressed: _paying ? null : () => _buyPlan(type),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 12),
        side: BorderSide(color: best ? kRPrimary : Colors.black26, width: best ? 2 : 1),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Column(children: [
        if (best) const Text('BEST VALUE', style: TextStyle(fontSize: 10, fontWeight: FontWeight.w800, color: kRPrimary)),
        Text(title, style: const TextStyle(color: kRMuted, fontSize: 12.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 2),
        Text(toolsNaira(price), style: const TextStyle(color: kRText, fontSize: 18, fontWeight: FontWeight.w900)),
      ]),
    );
  }

  Widget _selector() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        DropdownButtonFormField<int>(
          value: _classId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Select Class', border: OutlineInputBorder()),
          items: [for (final c in _classes) DropdownMenuItem(value: toolsInt(c['class_id']), child: Text('${c['class_name']}'))],
          onChanged: (v) => setState(() {
            _classId = v;
            _loaded = false;
          }),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          value: _sessionId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Select Session', border: OutlineInputBorder()),
          items: [for (final s in _sessions) DropdownMenuItem(value: toolsInt(s['id']), child: Text('${s['session_name']}'))],
          onChanged: (v) => setState(() {
            _sessionId = v;
            _loaded = false;
          }),
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<int>(
          value: _termId,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Select Term', border: OutlineInputBorder()),
          items: [for (final t in _terms) DropdownMenuItem(value: toolsInt(t['id']), child: Text('${t['term_name']}'))],
          onChanged: (v) => setState(() {
            _termId = v;
            _loaded = false;
          }),
        ),
        const SizedBox(height: 14),
        ElevatedButton.icon(
          onPressed: (_studentsLoading || _locked) ? null : _loadStudents,
          style: ElevatedButton.styleFrom(backgroundColor: kRPrimary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          icon: _studentsLoading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.search),
          label: Text(_locked ? 'Get result access first' : 'Load Students', style: const TextStyle(fontWeight: FontWeight.w800)),
        ),
      ]),
    );
  }

  List<Widget> _studentList() {
    if (_students.isEmpty) {
      return const [
        Padding(padding: EdgeInsets.all(24), child: Center(child: Text('No students found in this class.', style: TextStyle(color: kRMuted)))),
      ];
    }
    return [
      _templateBanner(),
      Text.rich(TextSpan(style: const TextStyle(fontSize: 14, color: kRText), children: [
        TextSpan(text: '$_className', style: const TextStyle(fontWeight: FontWeight.w800)),
        TextSpan(text: '  •  $_sessionName  •  $_termName\n'),
        TextSpan(text: '${_students.length}', style: const TextStyle(fontWeight: FontWeight.w800, color: kRPrimary)),
        const TextSpan(text: ' students, '),
        TextSpan(text: '$_finalized', style: const TextStyle(fontWeight: FontWeight.w800, color: kRGreen)),
        const TextSpan(text: ' with finalized results'),
      ])),
      const SizedBox(height: 10),
      ElevatedButton.icon(
        onPressed: _finalized == 0 ? null : _openAll,
        style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFFDC3545), foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
        icon: const Icon(Icons.picture_as_pdf, size: 18),
        label: const Text('View / Download All Results', style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      const SizedBox(height: 12),
      for (var i = 0; i < _students.length; i++) _studentRow(_students[i], i),
    ];
  }

  Widget _studentRow(Map<String, dynamic> s, int i) {
    final fin = s['finalized'] == true;
    final adm = '${s['admission_number'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openOne(s),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            SizedBox(width: 24, child: Text('${i + 1}', style: const TextStyle(fontWeight: FontWeight.w800, color: kRMuted))),
            RAvatar(name: '${s['fullname']}', url: '${s['photo_url'] ?? ''}', size: 44),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${s['fullname']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kRText)),
                const SizedBox(height: 2),
                Text('ID: ${s['idnumber']}${adm.isEmpty ? '' : '  |  Admission: $adm'}', style: const TextStyle(fontSize: 12, color: kRMuted)),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: (fin ? kRGreen : Colors.grey).withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
              child: Text(fin ? 'Finalized' : (toolsInt(s['subject_count']) > 0 ? 'Pending' : 'No result'), style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w800, color: fin ? kRGreen : Colors.grey.shade700)),
            ),
            if (fin) const Icon(Icons.chevron_right, color: kRMuted),
          ]),
        ),
      ),
    );
  }
}
