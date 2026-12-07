// flutter_payment_screen.dart
// Portal admin — School Fees (mirrors payment.php). No payment gateway.
//   Students : choose session / term / class, see who has paid, part-paid or not paid, and record payments
//              (cash, bank transfer, POS …) for one or many students at once
//   Pending  : payments students marked as "I have paid" — verify or reject them
//   Fees     : the fee for each class, session and term
//   Bank     : the school's bank details shown to students
// API: https://schoolsmirror.com/flutter_payment.php — needs flutter_payment_api.dart, flutter_result_common.dart

import 'package:flutter/material.dart';
import 'flutter_payment_api.dart';
import 'flutter_result_common.dart';

class FlutterPaymentScreen extends StatefulWidget {
  final String? token;
  const FlutterPaymentScreen({super.key, this.token});

  @override
  State<FlutterPaymentScreen> createState() => _FlutterPaymentScreenState();
}

class _FlutterPaymentScreenState extends State<FlutterPaymentScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 4, vsync: this)..addListener(() => setState(() {}));
  String? _token;
  bool _loading = true;
  String? _error;

  Map<String, dynamic> _stats = {};
  List<Map<String, dynamic>> _sessions = [], _terms = [], _classes = [], _modes = [];
  int _sessionId = 0, _termId = 0, _classId = 0;

  bool _studentsLoading = false, _loaded = false;
  List<Map<String, dynamic>> _students = [];
  Map<String, dynamic> _summary = {};
  double _stdFee = 0;
  final Set<int> _selected = {};
  String _filter = 'all', _search = '';

  List<Map<String, dynamic>> _pending = [], _fees = [];

  final _bank = {for (final k in ['bank_name', 'account_name', 'account_number', 'swift_code', 'bank_address', 'instructions']) k: TextEditingController()};
  bool _bankSaving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    for (final c in _bank.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _toast(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : kRGreen, behavior: SnackBarBehavior.floating));
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = await payToken(widget.token);
      _token = t;
      final r = await PayApi.call(t, 'overview');
      if (r['success'] != true) throw Exception(r['message'] ?? 'Could not load fees');
      final d = payMap(r['data']);
      final bank = d['bank'] is Map ? payMap(d['bank']) : <String, dynamic>{};
      for (final e in _bank.entries) {
        e.value.text = payStr(bank[e.key]);
      }
      if (!mounted) return;
      setState(() {
        _stats = payMap(d['stats']);
        _sessions = payMaps(d['sessions']);
        _terms = payMaps(d['terms']);
        _classes = payMaps(d['classes']);
        _modes = payMaps(d['modes']);
        if (_sessionId == 0 && _sessions.isNotEmpty) _sessionId = payInt(_sessions.first['id']);
        if (_termId == 0 && _terms.isNotEmpty) _termId = payInt(_terms.first['id']);
        _loading = false;
      });
      _loadPending();
      _loadFees();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e'.replaceFirst('Exception: ', '');
        _loading = false;
      });
    }
  }

  Future<void> _loadStudents() async {
    if (_sessionId == 0 || _termId == 0) {
      _toast('Choose a session and a term.', error: true);
      return;
    }
    setState(() => _studentsLoading = true);
    final r = await PayApi.call(_token!, 'students', {'session_id': '$_sessionId', 'term_id': '$_termId', if (_classId > 0) 'class_id': '$_classId'});
    if (!mounted) return;
    if (r['success'] != true) {
      setState(() => _studentsLoading = false);
      _toast('${r['message'] ?? 'Could not load students'}', error: true);
      return;
    }
    final d = payMap(r['data']);
    setState(() {
      _students = payMaps(d['students']);
      _summary = payMap(d['summary']);
      _stdFee = payNum(d['standard_fee']);
      _selected.clear();
      _loaded = true;
      _studentsLoading = false;
    });
  }

  Future<void> _loadPending() async {
    final r = await PayApi.call(_token!, 'pending');
    if (mounted && r['success'] == true) setState(() => _pending = payMaps(payMap(r['data'])['pending']));
  }

  Future<void> _loadFees() async {
    final r = await PayApi.call(_token!, 'fees');
    if (mounted && r['success'] == true) setState(() => _fees = payMaps(payMap(r['data'])['fees']));
  }

  Future<void> _refreshAll() async {
    final r = await PayApi.call(_token!, 'overview');
    if (mounted && r['success'] == true) setState(() => _stats = payMap(payMap(r['data'])['stats']));
    await Future.wait([_loadPending(), _loadFees(), if (_loaded) _loadStudents()]);
  }

  // ───────────────────────────── actions ─────────────────────────────
  Future<void> _record(List<Map<String, dynamic>> who) async {
    if (who.isEmpty) return;
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _RecordSheet(token: _token!, students: who, sessionId: _sessionId, termId: _termId, modes: _modes, suggested: who.length == 1 && payNum(who.first['balance']) > 0 ? payNum(who.first['balance']) : _stdFee),
    );
    if (msg != null) {
      _toast(msg);
      _refreshAll();
    }
  }

  Future<void> _verify(Map<String, dynamic> p, bool ok) async {
    String notes = '';
    if (!ok) {
      final c = TextEditingController();
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Reject this payment?'),
          content: TextField(controller: c, maxLines: 2, decoration: const InputDecoration(labelText: 'Reason (optional)', border: OutlineInputBorder())),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), child: const Text('Reject')),
          ],
        ),
      );
      notes = c.text.trim();
      c.dispose();
      if (go != true) return;
    } else {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Verify this payment?'),
          content: Text('${p['fullname']} paid ${payNaira(payNum(p['amount']))} for ${p['term_name']} ${p['session_name']}.\n\nA payment record and receipt will be created.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Verify')),
          ],
        ),
      );
      if (go != true) return;
    }
    final r = await PayApi.call(_token!, 'verify', {'pending_id': '${p['id']}', 'status': ok ? 'verified' : 'rejected', 'notes': notes});
    _toast('${r['message'] ?? ''}', error: r['success'] != true);
    if (r['success'] == true) _refreshAll();
  }

  Future<void> _feeSheet([Map<String, dynamic>? fee]) async {
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _FeeSheet(token: _token!, fee: fee, sessions: _sessions, terms: _terms, classes: _classes, sessionId: _sessionId, termId: _termId),
    );
    if (msg != null) {
      _toast(msg);
      _loadFees();
      if (_loaded) _loadStudents();
    }
  }

  Future<void> _deleteFee(Map<String, dynamic> f) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete this fee?'),
        content: Text('${f['class_name']} · ${f['term_name']} ${f['session_name']} (${payNaira(payNum(f['amount']))}) will be removed.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true) return;
    final r = await PayApi.call(_token!, 'fee_delete', {'fee_id': '${f['fee_id']}'});
    _toast('${r['message'] ?? ''}', error: r['success'] != true);
    if (r['success'] == true) _loadFees();
  }

  Future<void> _saveBank() async {
    setState(() => _bankSaving = true);
    final r = await PayApi.call(_token!, 'bank_save', {for (final e in _bank.entries) e.key: e.value.text.trim()});
    if (!mounted) return;
    setState(() => _bankSaving = false);
    _toast('${r['message'] ?? ''}', error: r['success'] != true);
  }

  Future<void> _history(Map<String, dynamic> s) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HistorySheet(token: _token!, student: s, sessionId: _sessionId, termId: _termId, onRecord: () {
        Navigator.pop(context);
        _record([s]);
      }),
    );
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
          title: const Text('Student Fees', style: TextStyle(fontWeight: FontWeight.w800)),
          actions: [IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load)],
          bottom: TabBar(
            controller: _tabs,
            isScrollable: true,
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [const Tab(text: 'Students'), Tab(text: 'Pending${_pending.isEmpty ? '' : ' (${_pending.length})'}'), const Tab(text: 'Fees'), const Tab(text: 'Bank')],
          ),
        ),
        floatingActionButton: _tabs.index == 2 && !_loading && _error == null ? FloatingActionButton.extended(onPressed: () => _feeSheet(), backgroundColor: kRPrimary, foregroundColor: Colors.white, icon: const Icon(Icons.add), label: const Text('Add fee')) : null,
        bottomNavigationBar: _tabs.index == 0 && _selected.isNotEmpty ? _selectionBar() : null,
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: kRPrimary))
            : _error != null
                ? Center(child: Padding(padding: const EdgeInsets.all(24), child: Column(mainAxisSize: MainAxisSize.min, children: [
                    const Icon(Icons.error_outline, color: Colors.red, size: 44),
                    const SizedBox(height: 10),
                    Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
                    const SizedBox(height: 14),
                    ElevatedButton.icon(onPressed: _load, icon: const Icon(Icons.refresh), label: const Text('Retry')),
                  ])))
                : TabBarView(controller: _tabs, children: [_studentsTab(), _pendingTab(), _feesTab(), _bankTab()]),
      ),
    );
  }

  Widget _selectionBar() => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 12, offset: const Offset(0, -3))]),
          child: Row(children: [
            TextButton(onPressed: () => setState(_selected.clear), child: const Text('Clear')),
            const SizedBox(width: 6),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: () => _record(_students.where((s) => _selected.contains(payInt(s['user_id']))).toList()),
                style: ElevatedButton.styleFrom(backgroundColor: kRGreen, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: const Icon(Icons.payments),
                label: Text('Record payment (${_selected.length})', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      );

  BoxDecoration get _card => BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]);

  // ───────────────────────────── students tab ─────────────────────────────
  Widget _students_filters() {
    List<DropdownMenuItem<int>> items(List<Map<String, dynamic>> l, {bool all = false}) => [
          if (all) const DropdownMenuItem(value: 0, child: Text('All classes')),
          for (final x in l) DropdownMenuItem(value: payInt(x['id']), child: Text(payStr(x['name']))),
        ];
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: _card,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: DropdownButtonFormField<int>(value: _sessionId == 0 ? null : _sessionId, isExpanded: true, decoration: const InputDecoration(labelText: 'Session', border: OutlineInputBorder()), items: items(_sessions), onChanged: (v) => setState(() => _sessionId = v ?? 0))),
          const SizedBox(width: 10),
          Expanded(child: DropdownButtonFormField<int>(value: _termId == 0 ? null : _termId, isExpanded: true, decoration: const InputDecoration(labelText: 'Term', border: OutlineInputBorder()), items: items(_terms), onChanged: (v) => setState(() => _termId = v ?? 0))),
        ]),
        const SizedBox(height: 10),
        DropdownButtonFormField<int>(value: _classId, isExpanded: true, decoration: const InputDecoration(labelText: 'Class', border: OutlineInputBorder()), items: items(_classes, all: true), onChanged: (v) => setState(() => _classId = v ?? 0)),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          onPressed: _studentsLoading ? null : _loadStudents,
          style: ElevatedButton.styleFrom(backgroundColor: kRPrimary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
          icon: _studentsLoading ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.search),
          label: const Text('Load students', style: TextStyle(fontWeight: FontWeight.w800)),
        ),
      ]),
    );
  }

  Widget _studentsTab() {
    final shown = _students.where((s) {
      if (_filter != 'all' && s['status'] != _filter) return false;
      if (_search.isEmpty) return true;
      final q = _search.toLowerCase();
      return payStr(s['fullname']).toLowerCase().contains(q) || payStr(s['admission_number']).toLowerCase().contains(q);
    }).toList();
    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 40), physics: const AlwaysScrollableScrollPhysics(), children: [
        Row(children: [
          Expanded(child: _stat('Collected', payNaira(payNum(_stats['total_revenue'])), kRGreen)),
          const SizedBox(width: 8),
          Expanded(child: _stat('Payments', '${payInt(_stats['total_payments'])}', kRPrimary)),
          const SizedBox(width: 8),
          Expanded(child: _stat('Discounts', payNaira(payNum(_stats['total_discount'])), const Color(0xFFF39C12))),
        ]),
        const SizedBox(height: 12),
        _students_filters(),
        if (_loaded) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: _card,
            child: Column(children: [
              Row(children: [
                _mini('Expected', payNaira(payNum(_summary['expected']))),
                _mini('Collected', payNaira(payNum(_summary['collected']))),
                _mini('Outstanding', payNaira(payNum(_summary['outstanding']))),
              ]),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  for (final f in const [['all', 'All'], ['paid', 'Paid'], ['partial', 'Partial'], ['unpaid', 'Unpaid'], ['pending', 'Pending'], ['no_fee', 'No fee']])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text('${f[1]}${f[0] == 'all' ? ' (${payInt(_summary['total'])})' : ' (${payInt(_summary[f[0]])})'}'),
                        selected: _filter == f[0],
                        selectedColor: (f[0] == 'all' ? kRPrimary : payStatusColor(f[0])).withOpacity(0.2),
                        onSelected: (_) => setState(() => _filter = f[0]),
                      ),
                    ),
                ]),
              ),
              const SizedBox(height: 10),
              TextField(onChanged: (v) => setState(() => _search = v.trim()), decoration: const InputDecoration(hintText: 'Search name or admission number', prefixIcon: Icon(Icons.search), isDense: true, border: OutlineInputBorder())),
              Row(children: [
                TextButton(onPressed: () => setState(() => _selected..clear()..addAll(shown.where((s) => s['status'] != 'paid' && s['status'] != 'no_fee').map((s) => payInt(s['user_id'])))), child: const Text('Select unpaid')),
                TextButton(onPressed: () => setState(_selected.clear), child: const Text('Clear')),
              ]),
            ]),
          ),
          const SizedBox(height: 10),
          if (shown.isEmpty) const Padding(padding: EdgeInsets.all(28), child: Center(child: Text('No students to show.', style: TextStyle(color: kRMuted)))),
          for (final s in shown) _studentRow(s),
        ],
      ]),
    );
  }

  Widget _stat(String label, String value, Color c) => Container(
        padding: const EdgeInsets.symmetric(vertical: 11, horizontal: 8),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), border: Border(left: BorderSide(color: c, width: 4)), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.05), blurRadius: 6, offset: const Offset(0, 2))]),
        child: Column(children: [
          FittedBox(child: Text(value, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w900, color: c))),
          Text(label, style: const TextStyle(fontSize: 10.5, color: kRMuted, fontWeight: FontWeight.w700)),
        ]),
      );

  Widget _mini(String l, String v) => Expanded(child: Column(children: [FittedBox(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 14.5, color: kRText))), Text(l, style: const TextStyle(fontSize: 10.5, color: kRMuted))]));

  Widget _studentRow(Map<String, dynamic> s) {
    final id = payInt(s['user_id']);
    final c = payStatusColor(payStr(s['status']));
    final sel = _selected.contains(id);
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: _card.copyWith(border: Border(left: BorderSide(color: c, width: 4))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _history(s),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(4, 10, 12, 10),
          child: Row(children: [
            Checkbox(value: sel, onChanged: (v) => setState(() => v == true ? _selected.add(id) : _selected.remove(id))),
            RAvatar(name: payStr(s['fullname']), url: payStr(s['photo_url']), size: 40),
            const SizedBox(width: 10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(payStr(s['fullname']), maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: kRText)),
                Text('${s['class_name']}${payStr(s['admission_number']).isEmpty ? '' : '  ·  ${s['admission_number']}'}', style: const TextStyle(fontSize: 11.8, color: kRMuted)),
                const SizedBox(height: 3),
                Text('Fee ${payNaira(payNum(s['fee_amount']))}  ·  Paid ${payNaira(payNum(s['paid_amount']))}${payNum(s['balance']) > 0 && payNum(s['fee_amount']) > 0 ? '  ·  Owes ${payNaira(payNum(s['balance']))}' : ''}', style: const TextStyle(fontSize: 11.8, color: kRText)),
              ]),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(color: c.withOpacity(0.14), borderRadius: BorderRadius.circular(20)),
              child: Text(payStr(s['status_text']), style: TextStyle(fontSize: 11, fontWeight: FontWeight.w800, color: c)),
            ),
          ]),
        ),
      ),
    );
  }

  // ───────────────────────────── pending tab ─────────────────────────────
  Widget _pendingTab() {
    if (_pending.isEmpty) {
      return RefreshIndicator(onRefresh: _refreshAll, child: ListView(children: const [Padding(padding: EdgeInsets.symmetric(vertical: 80, horizontal: 24), child: Column(children: [Icon(Icons.inbox_outlined, size: 56, color: kRMuted), SizedBox(height: 10), Text('Nothing waiting to be verified.', style: TextStyle(color: kRMuted, fontWeight: FontWeight.w700))]))]));
    }
    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 40), children: [
        for (final p in _pending)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            padding: const EdgeInsets.all(14),
            decoration: _card.copyWith(border: Border(left: BorderSide(color: payStatusColor('pending'), width: 4))),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                RAvatar(name: payStr(p['fullname']), url: payStr(p['photo_url']), size: 42),
                const SizedBox(width: 10),
                Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(payStr(p['fullname']), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kRText)),
                  Text('${p['class_name']}  ·  ${p['term_name']} ${p['session_name']}', style: const TextStyle(fontSize: 12, color: kRMuted)),
                  Text('Marked ${payDate(p['marked_at'])}', style: const TextStyle(fontSize: 11.5, color: kRMuted)),
                ])),
                Text(payNaira(payNum(p['amount'])), style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: kRGreen)),
              ]),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: OutlinedButton.icon(onPressed: () => _verify(p, false), icon: const Icon(Icons.close, size: 18, color: Colors.red), label: const Text('Reject', style: TextStyle(color: Colors.red)))),
                const SizedBox(width: 10),
                Expanded(child: ElevatedButton.icon(onPressed: () => _verify(p, true), style: ElevatedButton.styleFrom(backgroundColor: kRGreen, foregroundColor: Colors.white), icon: const Icon(Icons.check, size: 18), label: const Text('Verify'))),
              ]),
            ]),
          ),
      ]),
    );
  }

  // ───────────────────────────── fees tab ─────────────────────────────
  Widget _feesTab() {
    if (_fees.isEmpty) {
      return RefreshIndicator(onRefresh: _refreshAll, child: ListView(children: const [Padding(padding: EdgeInsets.symmetric(vertical: 80, horizontal: 24), child: Column(children: [Icon(Icons.request_quote_outlined, size: 56, color: kRMuted), SizedBox(height: 10), Text('No fees set yet.\nTap “Add fee” to set the fee for a class.', textAlign: TextAlign.center, style: TextStyle(color: kRMuted, fontWeight: FontWeight.w700))]))]));
    }
    return RefreshIndicator(
      onRefresh: _refreshAll,
      child: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 100), children: [
        for (final f in _fees)
          Container(
            margin: const EdgeInsets.only(bottom: 10),
            decoration: _card,
            child: ListTile(
              onTap: () => _feeSheet(f),
              leading: Container(width: 44, height: 44, decoration: BoxDecoration(color: const Color(0xFFF0F4FF), borderRadius: BorderRadius.circular(12)), child: const Icon(Icons.request_quote, color: kRPrimary)),
              title: Text(payStr(f['class_name']), style: const TextStyle(fontWeight: FontWeight.w800, color: kRText)),
              subtitle: Text('${f['term_name']}  ·  ${f['session_name']}', style: const TextStyle(fontSize: 12.5, color: kRMuted)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(payNaira(payNum(f['amount'])), style: const TextStyle(fontWeight: FontWeight.w900, color: kRGreen, fontSize: 15)),
                IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline, color: Colors.red), onPressed: () => _deleteFee(f)),
              ]),
            ),
          ),
      ]),
    );
  }

  // ───────────────────────────── bank tab ─────────────────────────────
  Widget _bankTab() {
    Widget f(String key, String label, {int lines = 1, TextInputType? type}) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(controller: _bank[key], maxLines: lines, keyboardType: type, decoration: InputDecoration(labelText: label, border: const OutlineInputBorder())),
        );
    return ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 40), children: [
      Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: const Color(0xFFF0F4FF), borderRadius: BorderRadius.circular(12)),
        child: const Row(children: [Icon(Icons.info_outline, color: kRPrimary), SizedBox(width: 10), Expanded(child: Text('Students see these details on their Payment screen so they know where to pay.', style: TextStyle(fontSize: 13)))]),
      ),
      const SizedBox(height: 14),
      Container(
        padding: const EdgeInsets.all(14),
        decoration: _card,
        child: Column(children: [
          f('bank_name', 'Bank name'),
          f('account_name', 'Account name'),
          f('account_number', 'Account number', type: TextInputType.number),
          f('swift_code', 'Swift code (optional)'),
          f('bank_address', 'Bank address (optional)'),
          f('instructions', 'Payment instructions (optional)', lines: 3),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: _bankSaving ? null : _saveBank,
              style: ElevatedButton.styleFrom(backgroundColor: kRPrimary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              icon: _bankSaving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save),
              label: const Text('Save bank details', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ),
        ]),
      ),
    ]);
  }
}

// ═════════════════════════════ record payment ═════════════════════════════
class _RecordSheet extends StatefulWidget {
  final String token;
  final List<Map<String, dynamic>> students, modes;
  final int sessionId, termId;
  final double suggested;
  const _RecordSheet({required this.token, required this.students, required this.sessionId, required this.termId, required this.modes, required this.suggested});

  @override
  State<_RecordSheet> createState() => _RecordSheetState();
}

class _RecordSheetState extends State<_RecordSheet> {
  late final TextEditingController _amount = TextEditingController(text: widget.suggested > 0 ? widget.suggested.toStringAsFixed(widget.suggested == widget.suggested.roundToDouble() ? 0 : 2) : '');
  final _discount = TextEditingController();
  final _prefix = TextEditingController(text: 'RCT');
  String _mode = 'cash';
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    _discount.dispose();
    _prefix.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final amt = double.tryParse(_amount.text.trim()) ?? 0;
    if (amt <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter an amount greater than zero.'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _busy = true);
    final r = await PayApi.call(widget.token, 'record', {
      'student_ids': widget.students.map((s) => payInt(s['user_id'])).join(','),
      'session_id': '${widget.sessionId}',
      'term_id': '${widget.termId}',
      'payment_mode': _mode,
      'amount': '$amt',
      'discount': '${double.tryParse(_discount.text.trim()) ?? 0}',
      'receipt_prefix': _prefix.text.trim(),
    });
    if (!mounted) return;
    if (r['success'] == true) {
      Navigator.pop(context, '${r['message']}');
    } else {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r['message'] ?? 'Could not record the payment'}'), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final one = widget.students.length == 1;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
        decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(10)))),
              const SizedBox(height: 14),
              Text(one ? 'Record payment' : 'Record payment for ${widget.students.length} students', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: kRText)),
              if (one) Text(payStr(widget.students.first['fullname']), style: const TextStyle(color: kRMuted)),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                value: _mode,
                decoration: const InputDecoration(labelText: 'Payment method', border: OutlineInputBorder()),
                items: [for (final m in widget.modes) DropdownMenuItem(value: payStr(m['key']), child: Text(payStr(m['label'])))],
                onChanged: (v) => setState(() => _mode = v ?? 'cash'),
              ),
              const SizedBox(height: 12),
              TextField(controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: InputDecoration(labelText: 'Amount paid (₦)', helperText: one ? null : 'Each selected student is credited this amount', border: const OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: _discount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Discount (₦, optional)', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: _prefix, textCapitalization: TextCapitalization.characters, decoration: const InputDecoration(labelText: 'Receipt prefix', border: OutlineInputBorder())),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _busy ? null : _go,
                style: ElevatedButton.styleFrom(backgroundColor: kRGreen, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                label: const Text('Record payment', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════ add / edit fee ═════════════════════════════
class _FeeSheet extends StatefulWidget {
  final String token;
  final Map<String, dynamic>? fee;
  final List<Map<String, dynamic>> sessions, terms, classes;
  final int sessionId, termId;
  const _FeeSheet({required this.token, required this.fee, required this.sessions, required this.terms, required this.classes, required this.sessionId, required this.termId});

  @override
  State<_FeeSheet> createState() => _FeeSheetState();
}

class _FeeSheetState extends State<_FeeSheet> {
  late int _session = widget.fee == null ? widget.sessionId : payInt(widget.fee!['session_id']);
  late int _term = widget.fee == null ? widget.termId : payInt(widget.fee!['term_id']);
  late int _class = widget.fee == null ? 0 : payInt(widget.fee!['class_id']);
  late final TextEditingController _amount = TextEditingController(text: widget.fee == null ? '' : payNum(widget.fee!['amount']).toStringAsFixed(0));
  bool _busy = false;

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    final editing = widget.fee != null;
    if ((!editing && (_class == 0 || _session == 0 || _term == 0)) || (double.tryParse(_amount.text.trim()) ?? 0) <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Choose the class, session and term and enter the fee.'), backgroundColor: Colors.red));
      return;
    }
    setState(() => _busy = true);
    final r = await PayApi.call(widget.token, 'fee_save', {
      'fee_id': '${editing ? widget.fee!['fee_id'] : 0}',
      'session_id': '$_session',
      'term_id': '$_term',
      'class_id': '$_class',
      'amount': _amount.text.trim(),
    });
    if (!mounted) return;
    if (r['success'] == true) {
      Navigator.pop(context, '${r['message']}');
    } else {
      setState(() => _busy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${r['message'] ?? 'Could not save the fee'}'), backgroundColor: Colors.red));
    }
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.fee != null;
    DropdownMenuItem<int> item(Map<String, dynamic> x) => DropdownMenuItem(value: payInt(x['id']), child: Text(payStr(x['name'])));
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(10)))),
              const SizedBox(height: 14),
              Text(editing ? 'Edit fee' : 'Add fee', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: kRText)),
              if (editing) Text('${widget.fee!['class_name']} · ${widget.fee!['term_name']} ${widget.fee!['session_name']}', style: const TextStyle(color: kRMuted)),
              const SizedBox(height: 14),
              if (!editing) ...[
                DropdownButtonFormField<int>(value: _class == 0 ? null : _class, isExpanded: true, decoration: const InputDecoration(labelText: 'Class', border: OutlineInputBorder()), items: widget.classes.map(item).toList(), onChanged: (v) => setState(() => _class = v ?? 0)),
                const SizedBox(height: 12),
                Row(children: [
                  Expanded(child: DropdownButtonFormField<int>(value: _session == 0 ? null : _session, isExpanded: true, decoration: const InputDecoration(labelText: 'Session', border: OutlineInputBorder()), items: widget.sessions.map(item).toList(), onChanged: (v) => setState(() => _session = v ?? 0))),
                  const SizedBox(width: 10),
                  Expanded(child: DropdownButtonFormField<int>(value: _term == 0 ? null : _term, isExpanded: true, decoration: const InputDecoration(labelText: 'Term', border: OutlineInputBorder()), items: widget.terms.map(item).toList(), onChanged: (v) => setState(() => _term = v ?? 0))),
                ]),
                const SizedBox(height: 12),
              ],
              TextField(controller: _amount, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Fee amount (₦)', border: OutlineInputBorder())),
              const SizedBox(height: 16),
              ElevatedButton.icon(
                onPressed: _busy ? null : _go,
                style: ElevatedButton.styleFrom(backgroundColor: kRPrimary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                label: Text(editing ? 'Save fee' : 'Add fee', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}

// ═════════════════════════════ a student's payments ═════════════════════════════
class _HistorySheet extends StatefulWidget {
  final String token;
  final Map<String, dynamic> student;
  final int sessionId, termId;
  final VoidCallback onRecord;
  const _HistorySheet({required this.token, required this.student, required this.sessionId, required this.termId, required this.onRecord});

  @override
  State<_HistorySheet> createState() => _HistorySheetState();
}

class _HistorySheetState extends State<_HistorySheet> {
  bool _loading = true;
  List<Map<String, dynamic>> _rows = [];

  @override
  void initState() {
    super.initState();
    PayApi.call(widget.token, 'student_payments', {'user_id': '${widget.student['user_id']}', 'session_id': '${widget.sessionId}', 'term_id': '${widget.termId}'}).then((r) {
      if (!mounted) return;
      setState(() {
        _rows = r['success'] == true ? payMaps(payMap(r['data'])['payments']) : [];
        _loading = false;
      });
    });
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.student;
    final c = payStatusColor(payStr(s['status']));
    return Container(
      constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.8),
      decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(10)))),
            const SizedBox(height: 14),
            Row(children: [
              RAvatar(name: payStr(s['fullname']), url: payStr(s['photo_url']), size: 48),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(payStr(s['fullname']), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800, color: kRText)),
                Text('${s['class_name']}${payStr(s['contact']).isEmpty ? '' : '  ·  ${s['contact']}'}', style: const TextStyle(color: kRMuted, fontSize: 12.5)),
              ])),
              Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4), decoration: BoxDecoration(color: c.withOpacity(0.14), borderRadius: BorderRadius.circular(20)), child: Text(payStr(s['status_text']), style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12))),
            ]),
            const SizedBox(height: 12),
            Row(children: [
              _kv('Fee', payNaira(payNum(s['fee_amount']))),
              _kv('Paid', payNaira(payNum(s['paid_amount']))),
              _kv('Balance', payNaira(payNum(s['balance']) < 0 ? 0 : payNum(s['balance']))),
            ]),
            const Divider(height: 24),
            Flexible(
              child: _loading
                  ? const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator(color: kRPrimary)))
                  : _rows.isEmpty
                      ? const Padding(padding: EdgeInsets.all(20), child: Center(child: Text('No payments recorded for this term.', style: TextStyle(color: kRMuted))))
                      : ListView(shrinkWrap: true, children: [
                          for (final p in _rows)
                            ListTile(
                              dense: true,
                              contentPadding: EdgeInsets.zero,
                              leading: const Icon(Icons.receipt_long, color: kRPrimary),
                              title: Text('${payNaira(payNum(p['amount_paid']))}${payNum(p['discount']) > 0 ? '  (discount ${payNaira(payNum(p['discount']))})' : ''}', style: const TextStyle(fontWeight: FontWeight.w800)),
                              subtitle: Text('${p['mode_label']}  ·  ${payDate(p['date'])}  ·  ${p['receipt_no']}', style: const TextStyle(fontSize: 12)),
                            ),
                        ]),
            ),
            const SizedBox(height: 10),
            ElevatedButton.icon(
              onPressed: widget.onRecord,
              style: ElevatedButton.styleFrom(backgroundColor: kRGreen, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 13), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              icon: const Icon(Icons.payments),
              label: const Text('Record a payment', style: TextStyle(fontWeight: FontWeight.w800)),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _kv(String l, String v) => Expanded(child: Column(children: [FittedBox(child: Text(v, style: const TextStyle(fontWeight: FontWeight.w900, fontSize: 16, color: kRText))), Text(l, style: const TextStyle(fontSize: 11, color: kRMuted))]));
}
