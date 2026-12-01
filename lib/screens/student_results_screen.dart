// lib/screens/student_results_screen.dart — students check their result
// NEW result: needs ID number + Serial PIN + PIN (same rules as resultLogin.php).
// Existing (older) results: no PIN — add them when you share that code.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'sm_api.dart';
import 'sm_ui.dart';

class StudentResultsScreen extends StatefulWidget {
  final String token;
  const StudentResultsScreen({super.key, required this.token});

  @override
  State<StudentResultsScreen> createState() => _StudentResultsScreenState();
}

class _StudentResultsScreenState extends State<StudentResultsScreen> {
  final _api = SmApi('flutter_student_results');
  bool _loading = true, _checking = false, _hide = true;
  String? _error, _formError;
  List<Map<String, dynamic>> _periods = [];
  String _idnumber = '', _name = '';
  Map<String, dynamic>? _result;
  final _serial = TextEditingController();
  final _pin = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _serial.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final r = await _api.call(widget.token, 'periods');
    if (!mounted) return;
    if (r['success'] == true) {
      final d = smMap(r['data']);
      setState(() {
        _periods = smMaps(d['periods']);
        _idnumber = smStr(d['idnumber']);
        _name = smStr(d['fullname']);
        _loading = false;
      });
    } else {
      setState(() {
        _error = SmApi.isNet(r) ? 'No internet connection. Checking a result needs the internet.' : smStr(r['message']);
        _loading = false;
      });
    }
  }

  Future<void> _check() async {
    final serial = _serial.text.trim(), pin = _pin.text.trim();
    if (serial.isEmpty || pin.isEmpty) {
      setState(() => _formError = 'Please enter your Serial PIN and PIN.');
      return;
    }
    FocusScope.of(context).unfocus();
    setState(() {
      _checking = true;
      _formError = null;
    });
    final r = await _api.call(widget.token, 'check_result', form: {'idnumber': _idnumber, 'serial_pin': serial, 'pin': pin}, timeout: 40);
    if (!mounted) return;
    setState(() => _checking = false);
    if (r['success'] == true) {
      _serial.clear();
      _pin.clear();
      setState(() => _result = smMap(r['data']));
    } else {
      setState(() => _formError = SmApi.isNet(r) ? 'No internet connection.' : smStr(r['message']));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_result != null) return _ResultView(data: _result!, onBack: () => setState(() => _result = null));
    final latest = _periods.where((p) => p['requires_pin'] == true).toList();
    final older = _periods.where((p) => p['requires_pin'] != true).toList();
    return Scaffold(
      backgroundColor: SM.bg1,
      body: SmBackground(
        child: Stack(children: [
          SafeArea(
            child: Column(children: [
              SmTopBar(title: 'My results', subtitle: 'Check your published result', onBack: () => Navigator.of(context).maybePop()),
              Expanded(
                child: _loading
                    ? const Center(child: SmLogoLoader(size: 100))
                    : _error != null
                        ? Center(child: Padding(padding: const EdgeInsets.all(24), child: SmGlass(radius: 26, padding: const EdgeInsets.all(22), child: Column(mainAxisSize: MainAxisSize.min, children: [
                            const Icon(Icons.cloud_off_rounded, size: 46, color: SM.amber),
                            const SizedBox(height: 10),
                            Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: SM.text, height: 1.4)),
                            const SizedBox(height: 16),
                            SmButton(label: 'Try again', onTap: _load),
                          ]))))
                        : ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 30), children: [
                            if (_periods.isEmpty)
                              const SmGlass(radius: 26, padding: EdgeInsets.all(26), child: Column(children: [Icon(Icons.hourglass_empty_rounded, size: 46, color: SM.faint), SizedBox(height: 12), Text('No published results yet', style: TextStyle(color: SM.text, fontSize: 17, fontWeight: FontWeight.w800)), SizedBox(height: 6), Text('Your results will show here as soon as your school publishes them.', textAlign: TextAlign.center, style: TextStyle(color: SM.muted, height: 1.4))])),
                            for (final p in latest) _newResultCard(p),
                            if (older.isNotEmpty) ...[
                              const SmSectionTitle('Existing results', sub: 'Earlier terms'),
                              for (final p in older)
                                Padding(
                                  padding: const EdgeInsets.only(bottom: 10),
                                  child: SmGlass(
                                    radius: 22,
                                    padding: const EdgeInsets.all(14),
                                    child: Row(children: [
                                      Container(width: 44, height: 44, decoration: BoxDecoration(color: SM.a(SM.faint, .2), borderRadius: BorderRadius.circular(15)), child: const Icon(Icons.history_edu_rounded, color: SM.muted)),
                                      const SizedBox(width: 12),
                                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(smStr(p['session_name']), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800)), Text(smStr(p['term_name']), style: const TextStyle(color: SM.muted, fontSize: 12.5))])),
                                      const SmPill('Coming soon', color: SM.amber),
                                    ]),
                                  ),
                                ),
                            ],
                          ]),
              ),
            ]),
          ),
          SmBusyOverlay(show: _checking, label: 'Checking your PIN…'),
        ]),
      ),
    );
  }

  InputDecoration _dec(String hint, IconData icon, {Widget? suffix}) => smInput(hint, icon: icon, suffix: suffix, accent: SM.orange);

  Widget _newResultCard(Map<String, dynamic> p) => SmGlass(
        radius: 30,
        padding: const EdgeInsets.all(18),
        gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [SM.a(SM.orange, .22), SM.a(SM.blue, .14)]),
        border: SM.a(SM.orange, .45),
        glow: SM.orange,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(width: 48, height: 48, decoration: BoxDecoration(gradient: SM.hot, borderRadius: BorderRadius.circular(16)), child: const Icon(Icons.verified_rounded, color: Colors.white, size: 26)),
            const SizedBox(width: 12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('New result', style: TextStyle(color: SM.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
              Text('${smStr(p['session_name'])} · ${smStr(p['term_name'])}', style: const TextStyle(color: SM.text, fontSize: 17, fontWeight: FontWeight.w800, height: 1.2)),
            ])),
            const SmPill('PIN needed', color: SM.orange, icon: Icons.lock_rounded),
          ]),
          const SizedBox(height: 16),
          if (_formError != null)
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: SM.a(SM.rose, .14), borderRadius: BorderRadius.circular(14), border: Border.all(color: SM.a(SM.rose, .5))),
              child: Row(children: [const Icon(Icons.error_outline_rounded, color: SM.rose, size: 19), const SizedBox(width: 8), Expanded(child: Text(_formError!, style: const TextStyle(color: SM.text, fontSize: 13.5, fontWeight: FontWeight.w600)))]),
            ),
          const Text('Your ID number', style: TextStyle(color: SM.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 15),
            decoration: BoxDecoration(color: SM.a(Colors.white, .06), borderRadius: BorderRadius.circular(16), border: Border.all(color: SM.glassLine)),
            child: Row(children: [const Icon(Icons.badge_rounded, size: 20, color: SM.muted), const SizedBox(width: 12), Expanded(child: Text(_idnumber, style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, letterSpacing: .4))), const Icon(Icons.lock_rounded, size: 17, color: SM.faint)]),
          ),
          const SizedBox(height: 14),
          const Text('Serial PIN', style: TextStyle(color: SM.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          TextField(controller: _serial, textCapitalization: TextCapitalization.characters, inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]'))], style: const TextStyle(color: SM.text, fontWeight: FontWeight.w700, letterSpacing: 1.2), cursorColor: SM.orange, decoration: _dec('Enter serial PIN', Icons.confirmation_number_rounded)),
          const SizedBox(height: 14),
          const Text('PIN', style: TextStyle(color: SM.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 6),
          TextField(
            controller: _pin,
            obscureText: _hide,
            keyboardType: TextInputType.visiblePassword,
            style: const TextStyle(color: SM.text, fontWeight: FontWeight.w700, letterSpacing: 1.2),
            cursorColor: SM.orange,
            decoration: _dec('Enter PIN', Icons.password_rounded, suffix: IconButton(icon: Icon(_hide ? Icons.visibility_off_outlined : Icons.visibility_outlined, color: SM.muted, size: 21), onPressed: () => setState(() => _hide = !_hide))),
            onSubmitted: (_) => _check(),
          ),
          const SizedBox(height: 18),
          SmButton(label: 'Check result', icon: Icons.search_rounded, gradient: SM.hot, glow: SM.orange, height: 56, onTap: _check),
          const SizedBox(height: 10),
          const Text('Each check uses one of the checks on your PIN card.', style: TextStyle(color: SM.muted, fontSize: 12)),
        ]),
      );
}

// ═════════════════════════════════════════════════════════════════════════════
//  The result
// ═════════════════════════════════════════════════════════════════════════════
class _ResultView extends StatelessWidget {
  final Map<String, dynamic> data;
  final VoidCallback onBack;
  const _ResultView({required this.data, required this.onBack});

  Color _gc(String g) {
    switch (g.trim().toUpperCase()) {
      case 'A': return SM.green;
      case 'B': return SM.cyan;
      case 'C': return SM.blueLight;
      case 'D': return SM.amber;
      case 'E': return SM.orange;
      default: return g.isEmpty ? SM.faint : SM.rose;
    }
  }

  String _safe(String s) => s.replaceAll(RegExp(r'[^\x00-\xFF]'), '?');

  Future<void> _pdf(BuildContext context) async {
    try {
      final st = smMap(data['student']), pe = smMap(data['period']), sm = smMap(data['summary']);
      final rows = smMaps(data['rows']);
      final doc = pw.Document();
      doc.addPage(pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.all(28),
        build: (c) => [
          pw.Text('Student result — ${_safe(smStr(pe['session_name']))} · ${_safe(smStr(pe['term_name']))}', style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          pw.Text('${_safe(smStr(st['fullname']))}   |   ID: ${smStr(st['idnumber'])}   |   ${_safe(smStr(st['class_name']))}'),
          pw.SizedBox(height: 10),
          pw.TableHelper.fromTextArray(
            headers: ['Subject', 'C.A 1', 'C.A 2', 'Exam', 'Total', 'Grade', 'Class avg', 'Pos.', 'Highest', 'Lowest', 'Remark'],
            data: [for (final r in rows) [_safe(smStr(r['subject'])), smStr(r['first_cbt']), smStr(r['second_cbt']), smStr(r['term_exam']), smStr(r['total_scores']), smStr(r['grade']), smStr(r['class_average']), smStr(r['subject_position']), smStr(r['highest_in_subject']), smStr(r['lowest_in_subject']), _safe(smStr(r['remark']))]],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 9),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
          ),
          pw.SizedBox(height: 10),
          pw.Text('Subjects: ${sm['subjects']}    Total: ${sm['total']}    Average: ${sm['average']}'),
          if (smStr(smMap(data['comments'])['teacher']).isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 8), child: pw.Text("Teacher's comment: ${_safe(smStr(smMap(data['comments'])['teacher']))}")),
          if (smStr(smMap(data['comments'])['proprietor']).isNotEmpty) pw.Text("Proprietor's comment: ${_safe(smStr(smMap(data['comments'])['proprietor']))}"),
        ],
      ));
      await Printing.sharePdf(bytes: await doc.save(), filename: 'result_${smStr(st['idnumber'])}.pdf');
    } catch (_) {
      if (context.mounted) smToast(context, 'Could not create the PDF.', kind: SmKind.error);
    }
  }

  Widget _cell(String label, String value, {Color? c}) => Container(
        width: 74,
        padding: const EdgeInsets.symmetric(vertical: 8),
        decoration: BoxDecoration(color: SM.a(Colors.white, .05), borderRadius: BorderRadius.circular(14), border: Border.all(color: SM.glassLine)),
        child: Column(children: [
          Text(value.isEmpty ? '—' : value, style: TextStyle(color: c ?? SM.text, fontWeight: FontWeight.w800, fontSize: 14.5)),
          const SizedBox(height: 2),
          Text(label, style: const TextStyle(color: SM.muted, fontSize: 10.5)),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final st = smMap(data['student']), pe = smMap(data['period']), sm = smMap(data['summary']), cm = smMap(data['comments']);
    final rows = smMaps(data['rows']);
    final psy = smMaps(data['psychomotor']), aff = smMaps(data['affective']);
    final left = smInt(data['remaining_checks']) ?? 0;
    return Scaffold(
      backgroundColor: SM.bg1,
      body: SmBackground(
        child: SafeArea(
          child: Column(children: [
            SmTopBar(title: 'Result', subtitle: '${smStr(pe['session_name'])} · ${smStr(pe['term_name'])}', onBack: onBack, actions: [SmIconBtn(icon: Icons.picture_as_pdf_rounded, onTap: () => _pdf(context))]),
            Expanded(
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 30), children: [
                SmGlass(
                  radius: 30,
                  padding: const EdgeInsets.all(18),
                  gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [SM.a(SM.blueLight, .28), SM.a(SM.violet, .12)]),
                  border: SM.a(SM.blueLight, .4),
                  child: Column(children: [
                    Row(children: [
                      SmAvatar(url: smStr(st['image_url']), name: smStr(st['fullname']), size: 64),
                      const SizedBox(width: 14),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(smStr(st['fullname']), style: const TextStyle(color: SM.text, fontSize: 19, fontWeight: FontWeight.w800, height: 1.2)),
                        const SizedBox(height: 4),
                        Text('ID ${smStr(st['idnumber'])}', style: const TextStyle(color: SM.muted, fontWeight: FontWeight.w700)),
                      ])),
                    ]),
                    const SizedBox(height: 12),
                    Align(alignment: Alignment.centerLeft, child: Wrap(spacing: 8, runSpacing: 8, children: [
                      SmPill(smStr(st['class_name']).isEmpty ? 'No class' : smStr(st['class_name']), color: SM.violet, icon: Icons.class_rounded),
                      if (smStr(st['department_name']).isNotEmpty) SmPill(smStr(st['department_name']), color: SM.cyan, icon: Icons.apartment_rounded),
                      SmPill('$left check${left == 1 ? '' : 's'} left on your PIN', color: left > 0 ? SM.green : SM.rose, icon: Icons.confirmation_number_rounded),
                    ])),
                  ]),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  _tile('Subjects', '${sm['subjects']}', SM.blueLight),
                  const SizedBox(width: 10),
                  _tile('Total', '${sm['total']}', SM.orange),
                  const SizedBox(width: 10),
                  _tile('Average', '${sm['average']}', SM.green),
                ]),
                const SmSectionTitle('Subject scores'),
                for (final r in rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: SmGlass(
                      radius: 24,
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Row(children: [
                          Expanded(child: Text(smStr(r['subject']), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 15.5, height: 1.25))),
                          Container(
                            width: 44, height: 44, alignment: Alignment.center,
                            decoration: BoxDecoration(color: SM.a(_gc(smStr(r['grade'])), .18), borderRadius: BorderRadius.circular(14), border: Border.all(color: SM.a(_gc(smStr(r['grade'])), .6))),
                            child: Text(smStr(r['grade']).isEmpty ? '—' : smStr(r['grade']), style: TextStyle(color: _gc(smStr(r['grade'])), fontWeight: FontWeight.w900, fontSize: 18)),
                          ),
                        ]),
                        const SizedBox(height: 12),
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          _cell('C.A 1', smStr(r['first_cbt'])),
                          _cell('C.A 2', smStr(r['second_cbt'])),
                          _cell('Exam', smStr(r['term_exam'])),
                          _cell('Total', smStr(r['total_scores']), c: SM.orange),
                          _cell('Class avg', smStr(r['class_average'])),
                          _cell('Position', smStr(r['subject_position'])),
                          _cell('Highest', smStr(r['highest_in_subject'])),
                          _cell('Lowest', smStr(r['lowest_in_subject'])),
                        ]),
                        if (smStr(r['remark']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: SmPill(smStr(r['remark']), color: _gc(smStr(r['grade'])))),
                      ]),
                    ),
                  ),
                if (smStr(cm['teacher']).isNotEmpty || smStr(cm['proprietor']).isNotEmpty) ...[
                  const SmSectionTitle('Comments'),
                  if (smStr(cm['teacher']).isNotEmpty) _comment("Teacher's comment", smStr(cm['teacher']), Icons.person_rounded, SM.cyan),
                  if (smStr(cm['proprietor']).isNotEmpty) _comment("Proprietor's comment", smStr(cm['proprietor']), Icons.school_rounded, SM.orange),
                ],
                if (psy.isNotEmpty || aff.isNotEmpty) ...[
                  const SmSectionTitle('Traits'),
                  if (psy.isNotEmpty) _traits('Psychomotor', psy, SM.cyan),
                  if (aff.isNotEmpty) _traits('Affective', aff, const Color(0xFFF472B6)),
                ],
                const SizedBox(height: 16),
                SmButton(label: 'Download PDF', icon: Icons.picture_as_pdf_rounded, onTap: () => _pdf(context)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _tile(String l, String v, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 14),
          decoration: BoxDecoration(color: SM.a(c, .12), borderRadius: BorderRadius.circular(20), border: Border.all(color: SM.a(c, .4))),
          child: Column(children: [Text(v, style: TextStyle(color: c, fontSize: 22, fontWeight: FontWeight.w800)), Text(l, style: const TextStyle(color: SM.muted, fontSize: 11.5, fontWeight: FontWeight.w600))]),
        ),
      );

  Widget _comment(String t, String text, IconData i, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: SmGlass(
          radius: 22,
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [Icon(i, size: 17, color: c), const SizedBox(width: 8), Text(t, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 13))]),
            const SizedBox(height: 8),
            Text(text, style: const TextStyle(color: SM.text, fontSize: 14, height: 1.5)),
          ]),
        ),
      );

  Widget _traits(String title, List<Map<String, dynamic>> list, Color c) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: SmGlass(
          radius: 22,
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 14)),
            const SizedBox(height: 8),
            for (final t in list)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(smStr(t['name']), style: const TextStyle(color: SM.text, fontSize: 13.5))),
                  for (var i = 1; i <= 5; i++) Icon(i <= (smInt(t['rating']) ?? 0) ? Icons.star_rounded : Icons.star_outline_rounded, size: 19, color: i <= (smInt(t['rating']) ?? 0) ? SM.amber : SM.faint),
                ]),
              ),
          ]),
        ),
      );
}
