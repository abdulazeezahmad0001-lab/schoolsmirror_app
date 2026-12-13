// student_result_view_screen.dart
// The student's result: Quick view (fast, works offline), the slide show with the school's background music, and the
// Report card in the template + colours the admin chose (opened only when tapped — it takes longer to build).
// Strong / weak subjects, how to improve and a motivation line are shown and are in the downloaded PDF. A result that was opened before is
// kept on the phone, so it still opens offline.
// API: https://schoolsmirror.com/flutter_student_result.php (action result) — needs student_result_api.dart

import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'sm_ui.dart';
import 'student_api.dart' show StudentCache;
import 'student_result_api.dart';
import 'flutter_result_reveal_screen.dart';
import 'result_template_pdf.dart';
import 'result_template_web.dart';

class StudentResultViewScreen extends StatefulWidget {
  final String token, title;
  final int sessionId, termId;
  const StudentResultViewScreen({super.key, required this.token, required this.sessionId, required this.termId, this.title = 'My Result'});

  @override
  State<StudentResultViewScreen> createState() => _StudentResultViewScreenState();
}

class _StudentResultViewScreenState extends State<StudentResultViewScreen> {
  bool _loading = true, _offline = false, _pdfBusy = false;
  String? _error;
  Map<String, dynamic> _d = {};
  int _tab = 1; // 1 = quick view (default, fast), 0 = report card in the admin's template (built only when tapped)
  bool _tplLoading = false;
  String? _tplError;
  String? _tplHtml; // the website's own page for this result (the admin's template)

  String get _cacheKey => 'result_${widget.sessionId}_${widget.termId}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await SrApi.call(widget.token, 'result', {'session_id': '${widget.sessionId}', 'term_id': '${widget.termId}'});
    if (!mounted) return;
    if (r['success'] == true) {
      final d = srMap(r['data']);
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
    if (SrApi.isNet(r)) {
      dynamic c;
      try {
        c = await StudentCache.get(_cacheKey);
      } catch (_) {}
      if (!mounted) return;
      setState(() {
        _d = c is Map ? Map<String, dynamic>.from(c) : {};
        _offline = true;
        _error = c is Map ? null : 'No internet connection, and this result has not been opened on this phone before.';
        _loading = false;
        _tab = 1; // the template view needs the internet
      });
      return;
    }
    setState(() {
      _error = srStr(r['message']);
      _loading = false;
    });
  }

  Future<void> _loadTemplate() async {
    setState(() {
      _tplLoading = true;
      _tplError = null;
    });
    final r = await SrApi.call(widget.token, 'result_html', {'session_id': '${widget.sessionId}', 'term_id': '${widget.termId}'});
    if (!mounted) return;
    if (r['success'] != true) {
      setState(() {
        _tplLoading = false;
        _tplError = srStr(r['message']);
      });
      return;
    }
    final html = srStr(srMap(r['data'])['html']);
    setState(() {
      _tplHtml = html.isEmpty ? null : html;
      _tplLoading = false;
      if (html.isEmpty) _tplError = 'The report card came back empty. Use the Quick view or the slides — both show the same result.';
    });
  }

  /// optional: the template page saved as a PDF (can take a while; falls back to the standard PDF)
  Future<void> _saveTemplatePdf() async {
    final html = _tplHtml;
    if (html == null || _pdfBusy) return;
    setState(() => _pdfBusy = true);
    final bytes = await templateHtmlToPdfSafe(html);
    if (!mounted) return;
    setState(() => _pdfBusy = false);
    if (bytes == null) {
      smToast(context, 'This phone could not make the template PDF. The PDF button at the top has the same result.', kind: SmKind.warn);
      return;
    }
    final name = 'Result_${srStr(srMap(_d['student'])['fullname'])}_${srStr(srMap(_d['term'])['term_name'])}.pdf'.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
    await Printing.sharePdf(bytes: bytes, filename: name);
  }

  Future<void> _pdf() async {
    if (_pdfBusy || _d.isEmpty) return;
    setState(() => _pdfBusy = true);
    try {
      // the download includes the strong / weak subjects, advice and motivation
      final bytes = await buildResultPdf(_d);
      final name = 'Result_${srStr(srMap(_d['student'])['fullname'])}_${srStr(srMap(_d['term'])['term_name'])}_${srStr(srMap(_d['term'])['session_name'])}.pdf'.replaceAll(RegExp(r'[^a-zA-Z0-9_.-]'), '_');
      await Printing.sharePdf(bytes: bytes, filename: name);
    } catch (e) {
      if (mounted) smToast(context, 'Could not create the PDF: $e', kind: SmKind.error);
    }
    if (mounted) setState(() => _pdfBusy = false);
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
                Expanded(child: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(color: SM.text, fontSize: 19, fontWeight: FontWeight.w800, letterSpacing: -.3))),
                if (_d.isNotEmpty) SmIconBtn(icon: _pdfBusy ? Icons.hourglass_top_rounded : Icons.picture_as_pdf_rounded, onTap: _pdfBusy ? null : _pdf),
              ]),
            ),
            Expanded(child: _loading ? const Center(child: SmLogoLoader(size: 110, label: 'Opening result…')) : (_error != null ? _errorBox() : _content())),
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
              const Icon(Icons.info_outline_rounded, size: 50, color: SM.amber),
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

  void _playSlides() {
    final reveal = srMap(_d['reveal']);
    if (reveal.isEmpty) {
      smToast(context, 'The slides are not ready yet. Pull down to refresh.', kind: SmKind.error);
      return;
    }
    Navigator.of(context).push(MaterialPageRoute(builder: (_) => FlutterResultRevealScreen(card: reveal, audioUrl: srStr(_d['audio_url']).isEmpty ? null : srStr(_d['audio_url']))));
  }

  Widget _content() {
    return Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        child: SmPress(
          onTap: _playSlides,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 13),
            decoration: BoxDecoration(gradient: SM.hot, borderRadius: BorderRadius.circular(18), boxShadow: [BoxShadow(color: SM.a(SM.orange, .4), blurRadius: 16, offset: const Offset(0, 6))]),
            child: const Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              Icon(Icons.play_circle_fill_rounded, color: Colors.white, size: 22),
              SizedBox(width: 8),
              Text('Play result slides', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 15)),
            ]),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
        child: Row(children: [
          Expanded(child: _tabBtn('Quick view', Icons.view_agenda_rounded, 1)),
          const SizedBox(width: 10),
          Expanded(child: _tabBtn('Report card', Icons.description_rounded, 0)),
        ]),
      ),
      Expanded(child: _tab == 0 ? _templateView() : _quickView()),
    ]);
  }

  Widget _tabBtn(String label, IconData icon, int i) {
    final on = _tab == i;
    return SmPress(
      onTap: () {
        setState(() => _tab = i);
        // the report card (website template -> PDF) takes longer, so it is only built when asked for
        if (i == 0 && _tplHtml == null && !_tplLoading) _loadTemplate();
      },
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: BoxDecoration(gradient: on ? SM.hot : null, color: on ? null : SM.a(Colors.white, .06), borderRadius: BorderRadius.circular(16), border: Border.all(color: on ? Colors.transparent : SM.glassLine)),
        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          Icon(icon, size: 17, color: on ? Colors.white : SM.muted),
          const SizedBox(width: 7),
          Text(label, style: TextStyle(color: on ? Colors.white : SM.text, fontWeight: FontWeight.w800, fontSize: 13.5)),
        ]),
      ),
    );
  }

  /// the result drawn with the template the admin chose: the website's own page, shown directly (fast)
  Widget _templateView() {
    if (_tplHtml != null) {
      return Column(children: [
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
            child: ClipRRect(borderRadius: BorderRadius.circular(16), child: TemplateWebView(html: _tplHtml!)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          child: SmButton(label: _pdfBusy ? 'Preparing PDF…' : 'Save this report card as PDF', icon: Icons.picture_as_pdf_rounded, onTap: _pdfBusy ? null : _saveTemplatePdf),
        ),
      ]);
    }
    if (_tplLoading) return const Center(child: SmLogoLoader(size: 100, label: 'Opening your report card…'));
    if (_tplError == null) return Center(child: Padding(padding: const EdgeInsets.all(24), child: SmButton(label: 'Open the report card', icon: Icons.description_rounded, onTap: _loadTemplate)));
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: SmGlass(
          radius: 26,
          padding: const EdgeInsets.all(22),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.description_outlined, size: 46, color: SM.amber),
            const SizedBox(height: 10),
            Text(_tplError ?? 'The report card is not ready yet.', textAlign: TextAlign.center, style: const TextStyle(color: SM.text, height: 1.4)),
            const SizedBox(height: 16),
            SmButton(label: 'Try again', icon: Icons.refresh_rounded, onTap: _loadTemplate),
          ]),
        ),
      ),
    );
  }

  Widget _quickView() {
    return RefreshIndicator(
      color: SM.orange,
      backgroundColor: SM.sheet,
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 40), physics: const AlwaysScrollableScrollPhysics(), children: [
        if (_offline)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: SM.a(SM.amber, .13), borderRadius: BorderRadius.circular(16), border: Border.all(color: SM.a(SM.amber, .45))),
            child: const Row(children: [Icon(Icons.wifi_off_rounded, color: SM.amber, size: 20), SizedBox(width: 10), Expanded(child: Text("You're offline — showing the copy saved on this phone.", style: TextStyle(color: SM.text, fontSize: 13)))]),
          ),
        ResultSheet(data: _d),
        const SizedBox(height: 14),
        SmButton(label: _pdfBusy ? 'Preparing PDF…' : 'Download / Share PDF', icon: Icons.picture_as_pdf_rounded, onTap: _pdfBusy ? null : _pdf),
      ]),
    );
  }
}

// ═════════════════════════════ the report card ═════════════════════════════
class ResultSheet extends StatelessWidget {
  final Map<String, dynamic> data;
  const ResultSheet({super.key, required this.data});

  @override
  Widget build(BuildContext context) {
    final p = ResultPalette.fromTemplate(data['template']);
    final st = srMap(data['student']), sc = srMap(data['school']), tm = srMap(data['term']), sum = srMap(data['summary']);
    final cols = srMaps(data['columns']);
    final subjects = srMaps(data['subjects']);
    final att = data['attendance'] is Map ? srMap(data['attendance']) : null;
    final traits = srMap(data['traits']);
    final grades = srMaps(data['grades']);
    final cm = srMap(data['comments']);
    final sig = srMap(data['signatures']);
    final next = tm['next_term'] is Map ? srMap(tm['next_term']) : null;
    final pos = srStr(sum['position']);

    return Container(
      decoration: BoxDecoration(color: p.cardBg, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.border), boxShadow: [BoxShadow(color: Colors.black.withOpacity(.25), blurRadius: 24, offset: const Offset(0, 10))]),
      clipBehavior: Clip.antiAlias,
      child: DefaultTextStyle(
        style: TextStyle(color: p.textDark, fontSize: 13),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          // header
          Container(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
            decoration: BoxDecoration(gradient: LinearGradient(colors: [p.primary, p.secondary], begin: Alignment.topLeft, end: Alignment.bottomRight)),
            child: Column(children: [
              if (srStr(sc['logo_url']).isNotEmpty)
                Container(
                  width: 64,
                  height: 64,
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.all(4),
                  decoration: const BoxDecoration(color: Colors.white, shape: BoxShape.circle),
                  child: ClipOval(child: Image.network(srStr(sc['logo_url']), fit: BoxFit.contain, errorBuilder: (_, __, ___) => Icon(Icons.school_rounded, color: p.primary))),
                ),
              Text(srStr(sc['name']).toUpperCase(), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w900, letterSpacing: .5)),
              if (srStr(sc['motto']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text('“${sc['motto']}”', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontStyle: FontStyle.italic, fontSize: 12))),
              if (srStr(sc['address']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text(srStr(sc['address']), textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 11))),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                decoration: BoxDecoration(color: Colors.white.withOpacity(.18), borderRadius: BorderRadius.circular(20)),
                child: Text('REPORT CARD  ·  ${tm['term_name']}  ·  ${tm['session_name']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w800, fontSize: 11.5, letterSpacing: .4)),
              ),
            ]),
          ),
          // student
          Padding(
            padding: const EdgeInsets.all(14),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 70,
                height: 70,
                decoration: BoxDecoration(color: p.background, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
                clipBehavior: Clip.antiAlias,
                child: srStr(st['photo_url']).isEmpty
                    ? Icon(Icons.person_rounded, size: 38, color: p.textLight)
                    : Image.network(srStr(st['photo_url']), fit: BoxFit.cover, errorBuilder: (_, __, ___) => Icon(Icons.person_rounded, size: 38, color: p.textLight)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(srStr(st['fullname']), style: TextStyle(fontSize: 16.5, fontWeight: FontWeight.w900, color: p.textDark)),
                  const SizedBox(height: 4),
                  _kv(p, 'ID', srStr(st['idnumber'])),
                  if (srStr(st['admission_number']).isNotEmpty) _kv(p, 'Admission No', srStr(st['admission_number'])),
                  _kv(p, 'Class', srStr(st['class_name']) + (st['is_transferred'] == true ? '  (from ${st['original_class_name']})' : '')),
                  if (srStr(st['department']) != 'N/A') _kv(p, 'Department', srStr(st['department'])),
                  if (srStr(st['gender']).isNotEmpty) _kv(p, 'Gender', srStr(st['gender'])),
                ]),
              ),
            ]),
          ),
          // summary chips
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: Row(children: [
              Expanded(child: _chip(p, 'Subjects', '${srInt(sum['subject_count'])}', p.primary)),
              const SizedBox(width: 8),
              Expanded(child: _chip(p, 'Total', srFmt(sum['total_score']), p.secondary)),
              const SizedBox(width: 8),
              Expanded(child: _chip(p, 'Average', srFmt(sum['average']), p.forScore(srNum(sum['average'])))),
              const SizedBox(width: 8),
              Expanded(child: _chip(p, 'Position', pos.isEmpty ? '–' : pos, p.accent, sub: srInt(sum['total_students']) > 0 ? 'of ${sum['total_students']}' : null)),
            ]),
          ),
          const SizedBox(height: 14),
          _title(p, 'Academic Performance'),
          // subjects table (scrolls sideways when there are many score columns)
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            child: _subjectsTable(p, cols, subjects),
          ),
          if (att != null) ...[
            _title(p, 'Attendance'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Present ${att['attended']} of ${att['opened']} days school was open${srStr(att['in_form']).isEmpty ? '' : '  ·  In form: ${att['in_form']}'}', style: TextStyle(color: p.textDark)),
                const SizedBox(height: 6),
                ClipRRect(borderRadius: BorderRadius.circular(6), child: LinearProgressIndicator(value: (srNum(att['percentage']) / 100).clamp(0.0, 1.0), minHeight: 9, color: p.success, backgroundColor: p.background)),
                const SizedBox(height: 3),
                Text('${srFmt(att['percentage'])}%', style: TextStyle(color: p.textLight, fontSize: 11.5, fontWeight: FontWeight.w700)),
              ]),
            ),
          ],
          if (srMaps(traits['affective']).isNotEmpty) ...[_title(p, 'Affective Domain'), _traitWrap(p, srMaps(traits['affective']))],
          if (srMaps(traits['psychomotor']).isNotEmpty) ...[_title(p, 'Psychomotor Skills'), _traitWrap(p, srMaps(traits['psychomotor']))],
          if (srStr(cm['teacher']).isNotEmpty || srStr(cm['proprietor']).isNotEmpty) ...[
            _title(p, 'Comments'),
            if (srStr(cm['teacher']).isNotEmpty) _comment(p, "Class Teacher's Comment", srStr(cm['teacher']), srStr(sig['teacher_url'])),
            if (srStr(cm['proprietor']).isNotEmpty) _comment(p, "Principal's Comment", srStr(cm['proprietor']), srStr(sig['proprietor_url'])),
          ],
          ..._coaching(p),
          if (next != null)
            Container(
              margin: const EdgeInsets.fromLTRB(14, 12, 14, 0),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: p.primary.withOpacity(.1), borderRadius: BorderRadius.circular(10), border: Border.all(color: p.primary.withOpacity(.35))),
              child: Row(children: [Icon(Icons.event_rounded, color: p.primary, size: 20), const SizedBox(width: 8), Expanded(child: Text('${next['label']}: ${next['date']}', style: TextStyle(fontWeight: FontWeight.w800, color: p.textDark)))]),
            ),
          if (grades.isNotEmpty) ...[
            _title(p, 'Grading Key'),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Wrap(spacing: 8, runSpacing: 6, children: [
                for (final g in grades)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(color: p.background, borderRadius: BorderRadius.circular(8), border: Border.all(color: p.border)),
                    child: Text('${g['grade']}  ${g['min'] == null ? '' : srFmt(g['min'])}${g['max'] == null ? '' : '–${srFmt(g['max'])}'}  ${g['remark']}'.trim(), style: TextStyle(fontSize: 10.8, color: p.textDark)),
                  ),
              ]),
            ),
          ],
          Container(
            margin: const EdgeInsets.only(top: 16),
            padding: const EdgeInsets.symmetric(vertical: 8),
            color: p.secondary,
            child: Text('Template: ${p.templateName}', textAlign: TextAlign.center, style: const TextStyle(color: Colors.white70, fontSize: 10.5)),
          ),
        ]),
      ),
    );
  }

  /// strong subjects, weak subjects with a tip each, advice and a motivation line
  List<Widget> _coaching(ResultPalette p) {
    final good = srMaps(data['strong_subjects']), weak = srMaps(data['weak_subjects']);
    final career = srMap(data['career']);
    final tips = srMaps(career['weak_advice']);
    final motivation = srStr(data['motivation']).trim();
    String tipFor(String name) {
      for (final t in tips) {
        if (srStr(t['name']) == name) return srStr(t['tip']);
      }
      return '';
    }

    Widget chipRow(List<Map<String, dynamic>> l, Color c) => Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Wrap(spacing: 8, runSpacing: 6, children: [
            for (final x in l)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: c.withOpacity(.12), borderRadius: BorderRadius.circular(20), border: Border.all(color: c.withOpacity(.4))),
                child: Text('${x['name']} · ${srFmt(x['score'])}%', style: TextStyle(fontSize: 11.8, fontWeight: FontWeight.w800, color: c)),
              ),
          ]),
        );

    return [
      if (good.isNotEmpty) ...[_title(p, 'Strong subjects'), chipRow(good, p.success)],
      if (weak.isNotEmpty) ...[
        _title(p, 'Needs improvement'),
        chipRow(weak, p.danger),
        for (final w in weak)
          if (tipFor(srStr(w['name'])).isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
              child: Text.rich(TextSpan(style: TextStyle(color: p.textDark, fontSize: 12.5, height: 1.4), children: [TextSpan(text: '${w['name']}: ', style: const TextStyle(fontWeight: FontWeight.w800)), TextSpan(text: tipFor(srStr(w['name'])))])),
            ),
      ],
      if (srStr(career['advice']).isNotEmpty) ...[
        _title(p, 'Advice for you'),
        Container(
          margin: const EdgeInsets.symmetric(horizontal: 14),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: p.primary.withOpacity(.08), borderRadius: BorderRadius.circular(12), border: Border(left: BorderSide(color: p.primary, width: 4))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (srStr(career['tier']).isNotEmpty) Text(srStr(career['tier']), style: TextStyle(fontWeight: FontWeight.w900, color: p.secondary, fontSize: 13)),
            const SizedBox(height: 3),
            Text('${srStr(career['posLine'])}${srStr(career['advice'])}', style: TextStyle(color: p.textDark, height: 1.45, fontSize: 12.8)),
          ]),
        ),
      ],
      if (motivation.isNotEmpty)
        Container(
          margin: const EdgeInsets.fromLTRB(14, 12, 14, 0),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: p.accent.withOpacity(.08), borderRadius: BorderRadius.circular(12)),
          child: Text('💡 $motivation', textAlign: TextAlign.center, style: TextStyle(color: p.textDark, fontStyle: FontStyle.italic, height: 1.4, fontSize: 12.8)),
        ),
    ];
  }

  Widget _kv(ResultPalette p, String k, String v) => Padding(
        padding: const EdgeInsets.only(bottom: 2),
        child: Text.rich(TextSpan(style: TextStyle(fontSize: 12.3, color: p.textDark), children: [TextSpan(text: '$k: ', style: TextStyle(color: p.textLight, fontWeight: FontWeight.w700)), TextSpan(text: v, style: const TextStyle(fontWeight: FontWeight.w700))])),
      );

  Widget _chip(ResultPalette p, String label, String value, Color c, {String? sub}) => Container(
        padding: const EdgeInsets.symmetric(vertical: 9),
        decoration: BoxDecoration(color: c.withOpacity(.1), borderRadius: BorderRadius.circular(12), border: Border.all(color: c.withOpacity(.35))),
        child: Column(children: [
          Text(value, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: 15.5)),
          Text(sub == null ? label : '$label $sub', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.textLight, fontSize: 9.8, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _title(ResultPalette p, String t) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 8),
        child: Row(children: [
          Container(width: 4, height: 16, decoration: BoxDecoration(color: p.accent, borderRadius: BorderRadius.circular(3))),
          const SizedBox(width: 8),
          Text(t.toUpperCase(), style: TextStyle(color: p.secondary, fontWeight: FontWeight.w900, fontSize: 12.5, letterSpacing: .6)),
        ]),
      );

  Widget _subjectsTable(ResultPalette p, List<Map<String, dynamic>> cols, List<Map<String, dynamic>> subjects) {
    Widget cell(String t, double w, {bool head = false, Color? color, bool bold = false, TextAlign align = TextAlign.center}) => Container(
          width: w,
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          child: Text(t, textAlign: align, style: TextStyle(color: head ? Colors.white : (color ?? p.textDark), fontWeight: head || bold ? FontWeight.w800 : FontWeight.w500, fontSize: head ? 11 : 12.3)),
        );
    const subjW = 130.0, scoreW = 58.0, totalW = 60.0, gradeW = 56.0, remW = 118.0;
    return Container(
      decoration: BoxDecoration(border: Border.all(color: p.border), borderRadius: BorderRadius.circular(10)),
      clipBehavior: Clip.antiAlias,
      child: Column(children: [
        Container(
          color: p.secondary,
          child: Row(children: [
            cell('Subject', subjW, head: true, align: TextAlign.left),
            for (final c in cols) cell(srStr(c['label']), scoreW, head: true),
            cell('Total', totalW, head: true),
            cell('Grade', gradeW, head: true),
            cell('Remark', remW, head: true, align: TextAlign.left),
          ]),
        ),
        for (var i = 0; i < subjects.length; i++)
          Container(
            color: i.isEven ? p.cardBg : p.background.withOpacity(.55),
            child: Row(children: [
              cell(srStr(subjects[i]['name']), subjW, bold: true, align: TextAlign.left),
              for (final c in cols) cell(srFmt(srMap(subjects[i]['scores'])[c['key']]), scoreW),
              cell(srFmt(subjects[i]['total']), totalW, bold: true, color: p.forScore(srNum(subjects[i]['total']))),
              cell(srStr(subjects[i]['grade']), gradeW, bold: true, color: p.forScore(srNum(subjects[i]['total']))),
              cell(srStr(subjects[i]['remark']), remW, align: TextAlign.left),
            ]),
          ),
        if (subjects.isEmpty) Padding(padding: const EdgeInsets.all(16), child: Text('No subjects found.', style: TextStyle(color: p.textLight))),
      ]),
    );
  }

  Widget _traitWrap(ResultPalette p, List<Map<String, dynamic>> items) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14),
        child: Wrap(spacing: 8, runSpacing: 6, children: [
          for (final t in items)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(color: p.background, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.border)),
              child: Text.rich(TextSpan(style: TextStyle(fontSize: 11.8, color: p.textDark), children: [TextSpan(text: '${t['name']}: '), TextSpan(text: srStr(t['rating']).isEmpty ? '–' : srStr(t['rating']), style: TextStyle(fontWeight: FontWeight.w900, color: p.primary))])),
            ),
        ]),
      );

  Widget _comment(ResultPalette p, String title, String text, String sigUrl) => Container(
        margin: const EdgeInsets.fromLTRB(14, 0, 14, 10),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: p.background.withOpacity(.6), borderRadius: BorderRadius.circular(12), border: Border(left: BorderSide(color: p.primary, width: 4))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: TextStyle(fontWeight: FontWeight.w900, color: p.secondary, fontSize: 12)),
          const SizedBox(height: 4),
          Text(text, style: TextStyle(color: p.textDark, height: 1.4, fontSize: 12.8)),
          if (sigUrl.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Image.network(sigUrl, height: 38, errorBuilder: (_, __, ___) => const SizedBox.shrink())),
        ]),
      );
}

// ═════════════════════════════ PDF ═════════════════════════════
PdfColor _pc(Color c) => PdfColor.fromInt(0xFF000000 | (c.value & 0xFFFFFF));

Future<pw.ImageProvider?> _img(String url) async {
  if (url.isEmpty) return null;
  try {
    return await networkImage(url);
  } catch (_) {
    return null;
  }
}

Future<Uint8List> buildResultPdf(Map<String, dynamic> d) async {
  final p = ResultPalette.fromTemplate(d['template']);
  final st = srMap(d['student']), sc = srMap(d['school']), tm = srMap(d['term']), sum = srMap(d['summary']);
  final cols = srMaps(d['columns']);
  final subjects = srMaps(d['subjects']);
  final att = d['attendance'] is Map ? srMap(d['attendance']) : null;
  final traits = srMap(d['traits']);
  final cm = srMap(d['comments']);
  final sig = srMap(d['signatures']);
  final next = tm['next_term'] is Map ? srMap(tm['next_term']) : null;

  final logo = await _img(srStr(sc['logo_url']));
  final photo = await _img(srStr(st['photo_url']));
  final tSig = await _img(srStr(sig['teacher_url']));
  final pSig = await _img(srStr(sig['proprietor_url']));

  final primary = _pc(p.primary), secondary = _pc(p.secondary), text = _pc(p.textDark), light = _pc(p.textLight), border = _pc(p.border), bg = _pc(p.background);
  final doc = pw.Document();

  pw.Widget kv(String k, String v) => pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 2),
        child: pw.RichText(text: pw.TextSpan(children: [pw.TextSpan(text: '$k: ', style: pw.TextStyle(color: light, fontSize: 9.5)), pw.TextSpan(text: v, style: pw.TextStyle(color: text, fontSize: 9.5, fontWeight: pw.FontWeight.bold))])),
      );
  pw.Widget title(String t) => pw.Padding(
        padding: const pw.EdgeInsets.only(top: 12, bottom: 5),
        child: pw.Row(children: [pw.Container(width: 3, height: 11, color: _pc(p.accent)), pw.SizedBox(width: 5), pw.Text(t.toUpperCase(), style: pw.TextStyle(color: secondary, fontSize: 10, fontWeight: pw.FontWeight.bold))]),
      );
  pw.Widget traitBlock(String t, List<Map<String, dynamic>> items) => items.isEmpty
      ? pw.SizedBox()
      : pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          title(t),
          pw.Wrap(spacing: 10, runSpacing: 4, children: [for (final i in items) pw.Text('${i['name']}: ${srStr(i['rating']).isEmpty ? '-' : i['rating']}', style: pw.TextStyle(fontSize: 9, color: text))]),
        ]);

  doc.addPage(pw.MultiPage(
    pageFormat: PdfPageFormat.a4,
    margin: const pw.EdgeInsets.all(26),
    build: (ctx) => [
      pw.Container(
        padding: const pw.EdgeInsets.all(12),
        decoration: pw.BoxDecoration(color: primary, borderRadius: pw.BorderRadius.circular(8)),
        child: pw.Row(children: [
          if (logo != null) pw.Container(width: 46, height: 46, margin: const pw.EdgeInsets.only(right: 12), decoration: const pw.BoxDecoration(color: PdfColors.white, shape: pw.BoxShape.circle), padding: const pw.EdgeInsets.all(3), child: pw.Image(logo)),
          pw.Expanded(
            child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
              pw.Text(srStr(sc['name']).toUpperCase(), style: pw.TextStyle(color: PdfColors.white, fontSize: 14, fontWeight: pw.FontWeight.bold)),
              if (srStr(sc['motto']).isNotEmpty) pw.Text(srStr(sc['motto']), style: pw.TextStyle(color: PdfColors.white, fontSize: 9, fontStyle: pw.FontStyle.italic)),
              if (srStr(sc['address']).isNotEmpty) pw.Text(srStr(sc['address']), style: const pw.TextStyle(color: PdfColors.white, fontSize: 8.5)),
              pw.SizedBox(height: 4),
              pw.Text('REPORT CARD  -  ${tm['term_name']}  -  ${tm['session_name']}', style: pw.TextStyle(color: PdfColors.white, fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
            ]),
          ),
        ]),
      ),
      pw.SizedBox(height: 10),
      pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
        if (photo != null) pw.Container(width: 58, height: 58, margin: const pw.EdgeInsets.only(right: 12), child: pw.Image(photo, fit: pw.BoxFit.cover)),
        pw.Expanded(
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Text(srStr(st['fullname']), style: pw.TextStyle(color: text, fontSize: 13, fontWeight: pw.FontWeight.bold)),
            pw.SizedBox(height: 3),
            kv('ID', srStr(st['idnumber'])),
            if (srStr(st['admission_number']).isNotEmpty) kv('Admission No', srStr(st['admission_number'])),
            kv('Class', srStr(st['class_name'])),
            if (srStr(st['gender']).isNotEmpty) kv('Gender', srStr(st['gender'])),
          ]),
        ),
        pw.Container(
          padding: const pw.EdgeInsets.all(8),
          decoration: pw.BoxDecoration(border: pw.Border.all(color: border), borderRadius: pw.BorderRadius.circular(6)),
          child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            kv('Subjects', '${srInt(sum['subject_count'])}'),
            kv('Total', srFmt(sum['total_score'])),
            kv('Average', srFmt(sum['average'])),
            kv('Position', srStr(sum['position']).isEmpty ? '-' : '${sum['position']}${srInt(sum['total_students']) > 0 ? ' of ${sum['total_students']}' : ''}'),
          ]),
        ),
      ]),
      title('Academic Performance'),
      pw.TableHelper.fromTextArray(
        headers: ['Subject', for (final c in cols) srStr(c['label']), 'Total', 'Grade', 'Remark'],
        data: [
          for (final s in subjects) [srStr(s['name']), for (final c in cols) srFmt(srMap(s['scores'])[c['key']]), srFmt(s['total']), srStr(s['grade']), srStr(s['remark'])],
        ],
        headerStyle: pw.TextStyle(color: PdfColors.white, fontWeight: pw.FontWeight.bold, fontSize: 8.5),
        headerDecoration: pw.BoxDecoration(color: secondary),
        cellStyle: pw.TextStyle(fontSize: 8.8, color: text),
        cellAlignments: {for (var i = 1; i <= cols.length + 2; i++) i: pw.Alignment.center},
        border: pw.TableBorder.all(color: border, width: .5),
        oddRowDecoration: pw.BoxDecoration(color: bg),
      ),
      if (att != null) ...[title('Attendance'), pw.Text('Present ${att['attended']} of ${att['opened']} days  (${srFmt(att['percentage'])}%)', style: pw.TextStyle(fontSize: 9.5, color: text))],
      traitBlock('Affective Domain', srMaps(traits['affective'])),
      traitBlock('Psychomotor Skills', srMaps(traits['psychomotor'])),
      ..._pdfCoaching(d, title, text),
      if (srStr(cm['teacher']).isNotEmpty || srStr(cm['proprietor']).isNotEmpty) title('Comments'),
      if (srStr(cm['teacher']).isNotEmpty)
        pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
          pw.Expanded(child: pw.Text("Class Teacher: ${cm['teacher']}", style: pw.TextStyle(fontSize: 9.5, color: text))),
          if (tSig != null) pw.Container(height: 28, margin: const pw.EdgeInsets.only(left: 8), child: pw.Image(tSig)),
        ]),
      if (srStr(cm['proprietor']).isNotEmpty)
        pw.Padding(
          padding: const pw.EdgeInsets.only(top: 4),
          child: pw.Row(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
            pw.Expanded(child: pw.Text("Principal: ${cm['proprietor']}", style: pw.TextStyle(fontSize: 9.5, color: text))),
            if (pSig != null) pw.Container(height: 28, margin: const pw.EdgeInsets.only(left: 8), child: pw.Image(pSig)),
          ]),
        ),
      if (next != null) pw.Padding(padding: const pw.EdgeInsets.only(top: 10), child: pw.Text('${next['label']}: ${next['date']}', style: pw.TextStyle(fontSize: 10, color: primary, fontWeight: pw.FontWeight.bold))),
    ],
  ));
  return doc.save();
}

/// strong / weak subjects, how to improve, advice and motivation for the PDF
List<pw.Widget> _pdfCoaching(Map<String, dynamic> d, pw.Widget Function(String) title, PdfColor text) {
  final good = srMaps(d['strong_subjects']), weak = srMaps(d['weak_subjects']);
  final career = srMap(d['career']);
  final tips = srMaps(career['weak_advice']);
  final motivation = srStr(d['motivation']).trim();
  String tipFor(String name) {
    for (final t in tips) {
      if (srStr(t['name']) == name) return srStr(t['tip']);
    }
    return '';
  }

  return [
    if (good.isNotEmpty) ...[title('Strong subjects'), pw.Text(good.map((x) => '${x['name']} (${srFmt(x['score'])}%)').join(',  '), style: pw.TextStyle(fontSize: 9.5, color: text))],
    if (weak.isNotEmpty) ...[
      title('Needs improvement'),
      pw.Text(weak.map((x) => '${x['name']} (${srFmt(x['score'])}%)').join(',  '), style: pw.TextStyle(fontSize: 9.5, color: text, fontWeight: pw.FontWeight.bold)),
      for (final w in weak)
        if (tipFor(srStr(w['name'])).isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 3), child: pw.Text('${w['name']}: ${tipFor(srStr(w['name']))}', style: pw.TextStyle(fontSize: 9, color: text))),
    ],
    if (srStr(career['advice']).isNotEmpty) ...[
      title('Advice'),
      if (srStr(career['tier']).isNotEmpty) pw.Text(srStr(career['tier']), style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: text)),
      pw.Text('${srStr(career['posLine'])}${srStr(career['advice'])}', style: pw.TextStyle(fontSize: 9.5, color: text)),
    ],
    if (motivation.isNotEmpty) pw.Padding(padding: const pw.EdgeInsets.only(top: 8), child: pw.Text(motivation, style: pw.TextStyle(fontSize: 9.5, color: text, fontStyle: pw.FontStyle.italic))),
  ];
}
