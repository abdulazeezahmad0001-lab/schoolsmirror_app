// lib/screens/flutter_pins_screen.dart — Generate PIN (mirrors generate_pin.php)
// monthly free slots + paid PINs, generate 1–100 PINs (1–5 checks each), list / search / filter,
// delete, clear expired, copy, share PDF cards. Buying more PINs stays on the website.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:url_launcher/url_launcher.dart';
import 'sm_api.dart';
import 'sm_ui.dart';

class FlutterPinsScreen extends StatefulWidget {
  final String token;
  const FlutterPinsScreen({super.key, required this.token});

  @override
  State<FlutterPinsScreen> createState() => _FlutterPinsScreenState();
}

class _FlutterPinsScreenState extends State<FlutterPinsScreen> {
  final _api = SmApi('flutter_pins');
  bool _loading = true, _listLoading = false;
  String? _error;
  Map<String, dynamic> _quota = {}, _counts = {};
  List<Map<String, dynamic>> _plans = [], _pins = [];
  String _filter = 'all', _search = '';
  int _page = 1, _pages = 1, _total = 0;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final r = await _api.call(widget.token, 'overview');
    if (!mounted) return;
    if (r['success'] != true) {
      setState(() {
        _error = SmApi.isNet(r) ? 'No internet connection.' : smStr(r['message']);
        _loading = false;
      });
      return;
    }
    final d = smMap(r['data']);
    setState(() {
      _quota = smMap(d['quota']);
      _counts = smMap(d['counts']);
      _plans = smMaps(d['plans']);
    });
    await _loadList(page: 1);
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _loadList({int? page}) async {
    final p = page ?? _page;
    setState(() => _listLoading = true);
    final r = await _api.call(widget.token, 'list', form: {'filter': _filter, 'search': _search, 'page': '$p', 'limit': '15'});
    if (!mounted) return;
    if (r['success'] == true) {
      final d = smMap(r['data']);
      setState(() {
        _pins = smMaps(d['pins']);
        _page = smInt(d['page']) ?? 1;
        _pages = smInt(d['total_pages']) ?? 1;
        _total = smInt(d['total']) ?? 0;
        _listLoading = false;
      });
    } else {
      setState(() => _listLoading = false);
      smToast(context, SmApi.isNet(r) ? 'No internet connection.' : smStr(r['message']), kind: SmKind.error);
    }
  }

  Future<void> _refreshAll() async {
    final r = await _api.call(widget.token, 'overview');
    if (r['success'] == true && mounted) {
      final d = smMap(r['data']);
      setState(() {
        _quota = smMap(d['quota']);
        _counts = smMap(d['counts']);
      });
    }
    await _loadList(page: _page);
  }

  // ───────────────────────────── actions ─────────────────────────────
  Future<void> _generate() async {
    final res = await smSheet<List<Map<String, dynamic>>>(context, (_) => _GenerateSheet(api: _api, token: widget.token, quota: _quota));
    if (res == null || !mounted) return;
    await _refreshAll();
    if (!mounted) return;
    await smSheet<void>(context, (_) => _GeneratedSheet(pins: res));
  }

  Future<void> _delete(Map<String, dynamic> p) async {
    final ok = await smConfirm(context, 'Delete this PIN?', 'Serial ${smStr(p['serial_pin'])} will be removed and its slot freed up.', yes: 'Delete', destructive: true, icon: Icons.delete_outline_rounded);
    if (ok != true) return;
    final r = await _api.call(widget.token, 'delete_pin', form: {'id': '${p['id']}'});
    if (!mounted) return;
    smToast(context, smStr(r['message']), kind: r['success'] == true ? SmKind.success : SmKind.error);
    if (r['success'] == true) _refreshAll();
  }

  Future<void> _bulk(String action, String title, String text) async {
    final ok = await smConfirm(context, title, text, yes: 'Yes, continue', destructive: true, icon: Icons.warning_amber_rounded);
    if (ok != true) return;
    final r = await _api.call(widget.token, action);
    if (!mounted) return;
    smToast(context, smStr(r['message']), kind: r['success'] == true ? SmKind.success : SmKind.error);
    if (r['success'] == true) _refreshAll();
  }

  Future<void> _exportUnused() async {
    smToast(context, 'Preparing the PIN cards…', kind: SmKind.info);
    final r = await _api.call(widget.token, 'list', form: {'filter': 'unused', 'page': '1', 'limit': '500'}, timeout: 40);
    if (!mounted) return;
    final pins = smMaps(smMap(r['data'])['pins']);
    if (r['success'] != true || pins.isEmpty) {
      smToast(context, pins.isEmpty && r['success'] == true ? 'There are no unused PINs to export.' : smStr(r['message']), kind: SmKind.warn);
      return;
    }
    await _cardsPdf(context, pins);
  }

  Future<void> _buyMore() async {
    try {
      await launchUrl(Uri.parse('https://schoolsmirror.com/generate_pin.php'), mode: LaunchMode.externalApplication);
    } catch (_) {
      if (mounted) smToast(context, 'Could not open the website.', kind: SmKind.error);
    }
  }

  // ───────────────────────────── BUILD ─────────────────────────────
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SM.bg1,
      body: SmBackground(
        child: SafeArea(
          child: Column(children: [
            SmTopBar(
              title: 'Generate PIN',
              subtitle: _loading ? 'Loading…' : '$_total PIN${_total == 1 ? '' : 's'}',
              onBack: () => Navigator.of(context).maybePop(),
              actions: [
                PopupMenuButton<String>(
                  color: SM.sheet,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: SM.glassLine)),
                  onSelected: (v) {
                    if (v == 'pdf') _exportUnused();
                    if (v == 'expired') _bulk('clear_expired', 'Clear expired PINs?', 'All expired PINs will be removed and their slots freed up.');
                    if (v == 'all') _bulk('delete_all', 'Delete ALL PINs?', 'Every PIN will be removed. This cannot be undone.');
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'pdf', child: Text('Export unused PINs (PDF)', style: TextStyle(color: SM.text))),
                    PopupMenuItem(value: 'expired', child: Text('Clear expired PINs', style: TextStyle(color: SM.text))),
                    PopupMenuItem(value: 'all', child: Text('Delete all PINs', style: TextStyle(color: SM.rose))),
                  ],
                  child: Container(width: 44, height: 44, decoration: BoxDecoration(color: SM.glass, borderRadius: BorderRadius.circular(16), border: Border.all(color: SM.glassLine)), child: const Icon(Icons.more_vert_rounded, color: SM.text)),
                ),
              ],
            ),
            Expanded(
              child: _loading
                  ? const Center(child: SmLogoLoader(size: 100))
                  : _error != null
                      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: SmGlass(radius: 26, padding: const EdgeInsets.all(22), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off_rounded, size: 46, color: SM.amber), const SizedBox(height: 10), Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: SM.text)), const SizedBox(height: 16), SmButton(label: 'Try again', onTap: _boot)]))))
                      : RefreshIndicator(
                          color: SM.orange,
                          backgroundColor: SM.sheet,
                          onRefresh: _refreshAll,
                          child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 24), children: [
                            _quotaCard(),
                            const SizedBox(height: 12),
                            Row(children: [
                              _count('Total', smInt(_counts['total']) ?? 0, SM.blueLight),
                              const SizedBox(width: 8),
                              _count('Unused', smInt(_counts['unused']) ?? 0, SM.green),
                              const SizedBox(width: 8),
                              _count('Used', smInt(_counts['used']) ?? 0, SM.orange),
                              const SizedBox(width: 8),
                              _count('Expired', smInt(_counts['expired']) ?? 0, SM.rose),
                            ]),
                            const SizedBox(height: 14),
                            SmButton(label: 'Generate PINs', icon: Icons.add_card_rounded, gradient: SM.hot, glow: SM.orange, height: 56, onTap: _generate),
                            const SizedBox(height: 18),
                            TextField(
                              controller: _searchCtrl,
                              style: const TextStyle(color: SM.text, fontWeight: FontWeight.w600),
                              cursorColor: SM.orange,
                              textInputAction: TextInputAction.search,
                              decoration: smInput('Search serial PIN or student ID', icon: Icons.search_rounded, dense: true, accent: SM.orange,
                                  suffix: _search.isEmpty ? null : IconButton(icon: const Icon(Icons.close_rounded, color: SM.muted, size: 19), onPressed: () { _searchCtrl.clear(); setState(() => _search = ''); _loadList(page: 1); })),
                              onSubmitted: (v) {
                                setState(() => _search = v.trim());
                                _loadList(page: 1);
                              },
                            ),
                            const SizedBox(height: 12),
                            SizedBox(
                              height: 46,
                              child: ListView(scrollDirection: Axis.horizontal, clipBehavior: Clip.none, children: [
                                for (final f in const [['all', 'All'], ['unused', 'Unused'], ['used', 'Used'], ['expired', 'Expired']]) ...[
                                  SmChoice(label: f[1], selected: _filter == f[0], color: f[0] == 'unused' ? SM.green : (f[0] == 'used' ? SM.orange : (f[0] == 'expired' ? SM.rose : SM.blueLight)), onTap: () {
                                    setState(() => _filter = f[0]);
                                    _loadList(page: 1);
                                  }),
                                  const SizedBox(width: 8),
                                ],
                              ]),
                            ),
                            const SizedBox(height: 14),
                            if (_listLoading && _pins.isEmpty)
                              const Padding(padding: EdgeInsets.all(30), child: Center(child: CircularProgressIndicator(color: SM.orange)))
                            else if (_pins.isEmpty)
                              const Padding(padding: EdgeInsets.symmetric(vertical: 40), child: Column(children: [Icon(Icons.vpn_key_off_rounded, size: 50, color: SM.faint), SizedBox(height: 10), Text('No PINs here', style: TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 16)), SizedBox(height: 4), Text('Generate some with the button above.', style: TextStyle(color: SM.muted))]))
                            else
                              AnimatedOpacity(opacity: _listLoading ? .5 : 1, duration: const Duration(milliseconds: 200), child: Column(children: _pins.map(_pinTile).toList())),
                          ]),
                        ),
            ),
            if (!_loading && _error == null && _pages > 1)
              Container(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                decoration: BoxDecoration(color: SM.a(SM.bg0, .94), border: Border(top: BorderSide(color: SM.glassLine))),
                child: Row(children: [
                  Expanded(child: SmButton(label: 'Previous', icon: Icons.chevron_left_rounded, outline: true, height: 46, onTap: _page > 1 && !_listLoading ? () => _loadList(page: _page - 1) : null)),
                  Padding(padding: const EdgeInsets.symmetric(horizontal: 14), child: Text('Page $_page of $_pages', style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 13.5))),
                  Expanded(child: SmButton(label: 'Next', icon: Icons.chevron_right_rounded, height: 46, onTap: _page < _pages && !_listLoading ? () => _loadList(page: _page + 1) : null)),
                ]),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _count(String l, int n, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(color: SM.a(c, .12), borderRadius: BorderRadius.circular(16), border: Border.all(color: SM.a(c, .4))),
          child: Column(children: [SmCount(n, style: TextStyle(color: c, fontSize: 19, fontWeight: FontWeight.w800)), Text(l, style: const TextStyle(color: SM.muted, fontSize: 11))]),
        ),
      );

  Widget _quotaCard() {
    final per = smInt(_quota['free_per_month']) ?? 0, left = smInt(_quota['free_left']) ?? 0, paid = smInt(_quota['paid_left']) ?? 0, avail = smInt(_quota['available']) ?? 0;
    return SmGlass(
      radius: 28,
      padding: const EdgeInsets.all(18),
      gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [SM.a(SM.blueLight, .26), SM.a(SM.violet, .12)]),
      border: SM.a(SM.blueLight, .4),
      child: Row(children: [
        SmRing(value: per == 0 ? 0 : left / per, size: 84, stroke: 8, color: left > 0 ? SM.green : SM.rose, child: Column(mainAxisSize: MainAxisSize.min, children: [Text('$left', style: const TextStyle(color: SM.text, fontSize: 24, fontWeight: FontWeight.w900, height: 1)), Text('of $per', style: const TextStyle(color: SM.muted, fontSize: 11))])),
        const SizedBox(width: 16),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Free slots this month', style: TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 15)),
            const SizedBox(height: 4),
            Text('Paid PINs left: $paid', style: const TextStyle(color: SM.muted, fontSize: 13)),
            Text('You can generate $avail now', style: TextStyle(color: avail > 0 ? SM.green : SM.rose, fontWeight: FontWeight.w800, fontSize: 13)),
            const SizedBox(height: 8),
            SmPress(onTap: _buyMore, child: const Row(mainAxisSize: MainAxisSize.min, children: [Icon(Icons.shopping_cart_rounded, size: 16, color: SM.orange), SizedBox(width: 6), Text('Buy more PINs on the website', style: TextStyle(color: SM.orange, fontWeight: FontWeight.w800, fontSize: 12.5))])),
          ]),
        ),
      ]),
    );
  }

  Color _sc(String s) => s == 'unused' ? SM.green : (s == 'used' ? SM.orange : SM.rose);

  Widget _pinTile(Map<String, dynamic> p) {
    final st = smStr(p['status']);
    final c = _sc(st);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SmGlass(
        radius: 22,
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Wrap(spacing: 6, children: [SmPill(st[0].toUpperCase() + st.substring(1), color: c), SmPill(p['is_paid'] == true ? 'PAID' : 'FREE', color: p['is_paid'] == true ? SM.violet : SM.cyan)]),
            const Spacer(),
            IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline_rounded, color: SM.rose, size: 21), onPressed: () => _delete(p)),
          ]),
          _line('Serial PIN', smStr(p['serial_pin'])),
          _line('PIN', smStr(p['pin'])),
          const SizedBox(height: 4),
          Wrap(spacing: 14, runSpacing: 4, children: [
            Text('${p['remaining_checks']} check${p['remaining_checks'] == 1 ? '' : 's'} left', style: const TextStyle(color: SM.muted, fontSize: 12)),
            Text('Expires ${smStr(p['expiry_date'])}', style: TextStyle(color: st == 'expired' ? SM.rose : SM.muted, fontSize: 12)),
            if (smStr(p['used_by_idnumber']).isNotEmpty) Text('Used by ${smStr(p['used_by_name']).isEmpty ? smStr(p['used_by_idnumber']) : '${smStr(p['used_by_name'])} (${smStr(p['used_by_idnumber'])})'}', style: const TextStyle(color: SM.orange, fontSize: 12, fontWeight: FontWeight.w700)),
          ]),
        ]),
      ),
    );
  }

  Widget _line(String l, String v) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          SizedBox(width: 78, child: Text(l, style: const TextStyle(color: SM.muted, fontSize: 12.5, fontWeight: FontWeight.w600))),
          Expanded(child: Text(v, style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 16, letterSpacing: 1.4))),
          IconButton(
            visualDensity: VisualDensity.compact,
            tooltip: 'Copy',
            icon: const Icon(Icons.copy_rounded, size: 18, color: SM.cyan),
            onPressed: () {
              Clipboard.setData(ClipboardData(text: v));
              smToast(context, '$l copied.', kind: SmKind.info);
            },
          ),
        ]),
      );
}

// ═════════════════════════════════════════════════════════════════════════════
class _GenerateSheet extends StatefulWidget {
  final SmApi api;
  final String token;
  final Map<String, dynamic> quota;
  const _GenerateSheet({required this.api, required this.token, required this.quota});

  @override
  State<_GenerateSheet> createState() => _GenerateSheetState();
}

class _GenerateSheetState extends State<_GenerateSheet> {
  int _num = 10, _checks = 5;
  bool _busy = false;
  String? _err;

  int get _avail => smInt(widget.quota['available']) ?? 0;

  Future<void> _go() async {
    if (_num < 1 || _num > 100) return setState(() => _err = 'Choose between 1 and 100 PINs.');
    setState(() {
      _busy = true;
      _err = null;
    });
    final r = await widget.api.call(widget.token, 'generate', form: {'num': '$_num', 'checks': '$_checks'}, timeout: 60);
    if (!mounted) return;
    if (r['success'] == true) {
      Navigator.pop(context, smMaps(smMap(r['data'])['pins']));
    } else {
      setState(() {
        _busy = false;
        _err = SmApi.isNet(r) ? 'No internet connection.' : smStr(r['message']);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return SmSheetFrameFit(
      title: 'Generate PINs',
      subtitle: 'You can generate $_avail now',
      icon: Icons.add_card_rounded,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_err != null) Container(margin: const EdgeInsets.only(bottom: 12), padding: const EdgeInsets.all(12), decoration: BoxDecoration(color: SM.a(SM.rose, .13), borderRadius: BorderRadius.circular(14), border: Border.all(color: SM.a(SM.rose, .5))), child: Text(_err!, style: const TextStyle(color: SM.text, fontSize: 13.5, height: 1.35))),
          const Text('How many PINs?', style: TextStyle(color: SM.text, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Row(children: [
            SmIconBtn(icon: Icons.remove_rounded, onTap: _num > 1 ? () => setState(() => _num--) : null),
            Expanded(child: Center(child: Text('$_num', style: const TextStyle(color: SM.text, fontSize: 34, fontWeight: FontWeight.w900)))),
            SmIconBtn(icon: Icons.add_rounded, onTap: _num < 100 ? () => setState(() => _num++) : null),
          ]),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [for (final n in const [5, 10, 20, 50, 100]) SmChoice(label: '$n', selected: _num == n, onTap: () => setState(() => _num = n))]),
          const SizedBox(height: 18),
          const Text('Checks per PIN', style: TextStyle(color: SM.text, fontWeight: FontWeight.w800)),
          const SizedBox(height: 10),
          Wrap(spacing: 8, runSpacing: 8, children: [for (var n = 1; n <= 5; n++) SmChoice(label: '$n', color: SM.orange, selected: _checks == n, onTap: () => setState(() => _checks = n))]),
          const SizedBox(height: 8),
          const Text('Each PIN expires after 90 days.', style: TextStyle(color: SM.muted, fontSize: 12)),
          const SizedBox(height: 18),
          SmButton(label: _busy ? 'Generating…' : 'Generate $_num PIN${_num == 1 ? '' : 's'}', icon: Icons.bolt_rounded, gradient: SM.hot, glow: SM.orange, loading: _busy, onTap: _go),
        ]),
      ),
    );
  }
}

class _GeneratedSheet extends StatelessWidget {
  final List<Map<String, dynamic>> pins;
  const _GeneratedSheet({required this.pins});

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .85,
      maxChildSize: .95,
      minChildSize: .5,
      builder: (_, sc) => SmSheetFrame(
        title: '${pins.length} PIN${pins.length == 1 ? '' : 's'} generated ✔',
        subtitle: 'Copy them or share the PDF cards',
        icon: Icons.check_circle_rounded,
        child: Column(children: [
          Expanded(
            child: ListView.builder(
              controller: sc,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              itemCount: pins.length,
              itemBuilder: (_, i) {
                final p = pins[i];
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: SmGlass(
                    radius: 18,
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      Text('${i + 1}', style: const TextStyle(color: SM.faint, fontWeight: FontWeight.w800)),
                      const SizedBox(width: 12),
                      Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text(smStr(p['serial_pin']), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, letterSpacing: 1.3)), Text('PIN ${smStr(p['pin'])}', style: const TextStyle(color: SM.orange, fontWeight: FontWeight.w800, letterSpacing: 1.3))])),
                      SmPill(p['is_paid'] == true ? 'PAID' : 'FREE', color: p['is_paid'] == true ? SM.violet : SM.cyan),
                    ]),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: Row(children: [
              Expanded(child: SmButton(label: 'Copy all', icon: Icons.copy_rounded, outline: true, height: 48, onTap: () {
                Clipboard.setData(ClipboardData(text: pins.map((p) => 'Serial: ${p['serial_pin']}  PIN: ${p['pin']}  (${p['remaining_checks']} checks)').join('\n')));
                smToast(context, 'All PINs copied.', kind: SmKind.info);
              })),
              const SizedBox(width: 10),
              Expanded(child: SmButton(label: 'PDF cards', icon: Icons.picture_as_pdf_rounded, height: 48, onTap: () => _cardsPdf(context, pins))),
            ]),
          ),
        ]),
      ),
    );
  }
}

Future<void> _cardsPdf(BuildContext context, List<Map<String, dynamic>> pins) async {
  try {
    final doc = pw.Document();
    doc.addPage(pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.all(24),
      build: (c) => [
        pw.Wrap(spacing: 10, runSpacing: 10, children: [
          for (final p in pins)
            pw.Container(
              width: 250,
              padding: const pw.EdgeInsets.all(12),
              decoration: pw.BoxDecoration(border: pw.Border.all(width: 1), borderRadius: pw.BorderRadius.circular(8)),
              child: pw.Column(crossAxisAlignment: pw.CrossAxisAlignment.start, children: [
                pw.Text('RESULT CHECKER PIN', style: pw.TextStyle(fontWeight: pw.FontWeight.bold, fontSize: 11)),
                pw.SizedBox(height: 8),
                pw.Text('Serial PIN: ${smStr(p['serial_pin'])}', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                pw.Text('PIN: ${smStr(p['pin'])}', style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 6),
                pw.Text('Checks: ${p['remaining_checks']}   Expires: ${smStr(p['expiry_date'])}', style: const pw.TextStyle(fontSize: 9)),
              ]),
            ),
        ]),
      ],
    ));
    await Printing.sharePdf(bytes: await doc.save(), filename: 'result_pins.pdf');
  } catch (_) {
    if (context.mounted) smToast(context, 'Could not create the PDF.', kind: SmKind.error);
  }
}
