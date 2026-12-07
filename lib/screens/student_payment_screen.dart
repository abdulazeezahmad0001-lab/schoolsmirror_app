// student_payment_screen.dart
// Student — School Fees (mirrors the student payment portal). No payment gateway:
//   * see the fee for the term, what has been paid and what is left
//   * see the school's bank details (tap to copy the account number)
//   * after paying at the bank, tap "I have paid" — the school verifies it and a receipt appears here
// The last view is kept so it still opens offline.
// API: https://schoolsmirror.com/flutter_payment.php (my_overview / mark_paid) — needs flutter_payment_api.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'flutter_payment_api.dart';
import 'sm_ui.dart';
import 'student_api.dart' show StudentCache;

class StudentPaymentScreen extends StatefulWidget {
  final String token;
  const StudentPaymentScreen({super.key, required this.token});

  @override
  State<StudentPaymentScreen> createState() => _StudentPaymentScreenState();
}

class _StudentPaymentScreenState extends State<StudentPaymentScreen> {
  static const _cacheKey = 'payment_overview';
  bool _loading = true, _offline = false;
  String? _error;
  Map<String, dynamic> _d = {};
  int _sessionId = 0, _termId = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({bool keepSelection = true}) async {
    final r = await PayApi.call(widget.token, 'my_overview', {if (keepSelection && _sessionId > 0) 'session_id': '$_sessionId', if (keepSelection && _termId > 0) 'term_id': '$_termId'});
    if (!mounted) return;
    if (r['success'] == true) {
      final d = payMap(r['data']);
      try {
        await StudentCache.put(_cacheKey, d);
      } catch (_) {}
      setState(() {
        _d = d;
        _sessionId = payInt(d['session_id']);
        _termId = payInt(d['term_id']);
        _offline = false;
        _error = null;
        _loading = false;
      });
      return;
    }
    if (PayApi.isNet(r)) {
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
      _error = payStr(r['message']);
      _loading = false;
    });
  }

  Future<void> _paid() async {
    final term = payMap(_d['term']);
    final balance = payNum(term['balance']);
    final c = TextEditingController(text: balance > 0 ? balance.toStringAsFixed(balance == balance.roundToDouble() ? 0 : 2) : '');
    final go = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: Container(
          decoration: const BoxDecoration(color: SM.sheet, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
          padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
          child: SafeArea(
            top: false,
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: SM.a(Colors.white, .2), borderRadius: BorderRadius.circular(10)))),
              const SizedBox(height: 16),
              const Text('I have paid', style: TextStyle(color: SM.text, fontSize: 19, fontWeight: FontWeight.w800)),
              const SizedBox(height: 4),
              const Text('Enter the amount you paid at the bank. The school will check it and confirm.', style: TextStyle(color: SM.muted, fontSize: 12.8, height: 1.4)),
              const SizedBox(height: 16),
              TextField(
                controller: c,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 20),
                decoration: InputDecoration(
                  labelText: 'Amount paid (₦)',
                  labelStyle: const TextStyle(color: SM.muted),
                  filled: true,
                  fillColor: SM.a(Colors.white, .06),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: SM.glassLine)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: SM.glassLine)),
                  focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: SM.cyan, width: 1.6)),
                ),
              ),
              const SizedBox(height: 18),
              SmButton(label: 'Tell the school', icon: Icons.check_circle_rounded, onTap: () => Navigator.pop(ctx, true)),
            ]),
          ),
        ),
      ),
    );
    final amount = double.tryParse(c.text.trim()) ?? 0;
    c.dispose();
    if (go != true || !mounted) return;
    if (amount <= 0) {
      smToast(context, 'Enter the amount you paid.', kind: SmKind.error);
      return;
    }
    final r = await PayApi.call(widget.token, 'mark_paid', {'session_id': '$_sessionId', 'term_id': '$_termId', 'amount_paid': '$amount'});
    if (!mounted) return;
    smToast(context, payStr(r['message']), kind: r['success'] == true ? SmKind.success : SmKind.error);
    if (r['success'] == true) _load();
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
                const Expanded(child: Text('School Fees', style: TextStyle(color: SM.text, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4))),
                SmIconBtn(icon: Icons.refresh_rounded, onTap: () {
                  setState(() => _loading = true);
                  _load();
                }),
              ]),
            ),
            Expanded(child: _loading ? const Center(child: SmLogoLoader(size: 110, label: 'Loading fees…')) : (_error != null ? _errorBox() : _content())),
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

  Color _c(String k) {
    switch (k) {
      case 'paid':
        return SM.green;
      case 'partial':
        return SM.amber;
      case 'unpaid':
        return SM.rose;
      case 'pending':
        return SM.blueLight;
    }
    return SM.muted;
  }

  Widget _content() {
    final term = payMap(_d['term']);
    final bank = _d['bank'] is Map ? payMap(_d['bank']) : null;
    final sessions = payMaps(_d['sessions']), terms = payMaps(_d['terms']);
    final pending = payMaps(term['pending']), history = payMaps(term['history']), breakdown = payMaps(_d['breakdown']);
    final fee = payNum(term['fee_amount']), paid = payNum(term['paid_amount']), balance = payNum(term['balance']);
    final pct = payNum(term['percentage']);
    final status = payStr(term['status']);
    final sc = _c(status);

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
        // session + term pickers
        Row(children: [
          Expanded(child: _picker('Session', _sessionId, sessions, (v) {
            setState(() {
              _sessionId = v;
              _loading = true;
            });
            _load();
          })),
          const SizedBox(width: 10),
          Expanded(child: _picker('Term', _termId, terms, (v) {
            setState(() {
              _termId = v;
              _loading = true;
            });
            _load();
          })),
        ]),
        const SizedBox(height: 14),
        // fee summary
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: const LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: [Color(0xFF4767C0), Color(0xFF2A3F86), Color(0xFF1B2A5E)]),
            border: Border.all(color: SM.a(Colors.white, .18)),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(payStr(payMap(_d['student'])['class_name']), style: TextStyle(color: SM.a(Colors.white, .8), fontSize: 13.5, fontWeight: FontWeight.w700))),
              SmPill(payStr(term['status_text']), color: sc),
            ]),
            const SizedBox(height: 10),
            Text(fee > 0 ? payNaira(fee) : 'No fee set', style: const TextStyle(color: Colors.white, fontSize: 32, fontWeight: FontWeight.w900, letterSpacing: -.5)),
            Text('Fee for this term', style: TextStyle(color: SM.a(Colors.white, .75), fontSize: 12.5)),
            if (fee > 0) ...[
              const SizedBox(height: 14),
              ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: (pct / 100).clamp(0.0, 1.0), minHeight: 9, color: SM.cyan, backgroundColor: SM.a(Colors.white, .15))),
              const SizedBox(height: 10),
              Row(children: [
                Expanded(child: _kv('Paid', payNaira(paid), SM.green)),
                Expanded(child: _kv('Balance', payNaira(balance), balance > 0 ? SM.amber : SM.green)),
                Expanded(child: _kv('Done', '${pct.toStringAsFixed(pct == pct.roundToDouble() ? 0 : 1)}%', Colors.white)),
              ]),
            ],
          ]),
        ),
        if (pending.isNotEmpty) ...[
          const SizedBox(height: 12),
          for (final p in pending)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: SM.a(SM.blueLight, .12), borderRadius: BorderRadius.circular(18), border: Border.all(color: SM.a(SM.blueLight, .45))),
              child: Row(children: [
                const Icon(Icons.hourglass_top_rounded, color: SM.blueLight),
                const SizedBox(width: 10),
                Expanded(child: Text('${payNaira(payNum(p['amount']))} is waiting for the school to verify (sent ${payDate(p['marked_at'])}).', style: const TextStyle(color: SM.text, fontSize: 13, height: 1.35))),
              ]),
            ),
        ],
        if (fee > 0 && balance > 0 && pending.isEmpty) ...[
          const SizedBox(height: 14),
          SmButton(label: 'I have paid', icon: Icons.check_circle_rounded, onTap: _paid),
        ],
        // bank details
        const SmSectionTitle('Where to pay'),
        if (bank == null)
          const SmGlass(radius: 22, padding: EdgeInsets.all(18), child: Text("The school hasn't added bank details yet. Please ask the school office how to pay.", style: TextStyle(color: SM.muted, height: 1.4)))
        else
          SmGlass(
            radius: 24,
            padding: const EdgeInsets.all(18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              _row('Bank', payStr(bank['bank_name'])),
              _row('Account name', payStr(bank['account_name'])),
              Row(children: [
                Expanded(child: _row('Account number', payStr(bank['account_number']), big: true)),
                SmIconBtn(icon: Icons.copy_rounded, onTap: () {
                  Clipboard.setData(ClipboardData(text: payStr(bank['account_number'])));
                  smToast(context, 'Account number copied.', kind: SmKind.success);
                }),
              ]),
              if (payStr(bank['swift_code']).isNotEmpty) _row('Swift code', payStr(bank['swift_code'])),
              if (payStr(bank['bank_address']).isNotEmpty) _row('Bank address', payStr(bank['bank_address'])),
              if (payStr(bank['instructions']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(payStr(bank['instructions']), style: const TextStyle(color: SM.muted, fontSize: 12.8, height: 1.4))),
            ]),
          ),
        if (history.isNotEmpty) ...[
          const SmSectionTitle('Receipts'),
          for (final h in history)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SmGlass(
                radius: 20,
                padding: const EdgeInsets.all(14),
                child: Row(children: [
                  Container(width: 42, height: 42, decoration: BoxDecoration(color: SM.a(SM.green, .16), borderRadius: BorderRadius.circular(14)), child: const Icon(Icons.receipt_long_rounded, color: SM.green)),
                  const SizedBox(width: 12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(payNaira(payNum(h['amount_paid'])), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 16)),
                    Text('${h['mode_label']}  ·  ${payDate(h['date'])}', style: const TextStyle(color: SM.muted, fontSize: 12.3)),
                    Text('Receipt ${h['receipt_no']}${payNum(h['discount']) > 0 ? '  ·  Discount ${payNaira(payNum(h['discount']))}' : ''}', style: const TextStyle(color: SM.faint, fontSize: 11.5)),
                  ])),
                ]),
              ),
            ),
        ],
        if (breakdown.isNotEmpty) ...[
          const SmSectionTitle('All terms'),
          for (final b in breakdown)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SmGlass(
                radius: 20,
                padding: const EdgeInsets.all(14),
                onTap: () {
                  setState(() {
                    _sessionId = payInt(b['session_id']);
                    _termId = payInt(b['term_id']);
                    _loading = true;
                  });
                  _load();
                },
                child: Row(children: [
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${b['term_name']} · ${b['session_name']}', style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 14.5)),
                    Text('Fee ${payNaira(payNum(b['amount']))}  ·  Paid ${payNaira(payNum(b['paid']))}', style: const TextStyle(color: SM.muted, fontSize: 12.3)),
                  ])),
                  SmPill(payStr(b['status_text']), color: _c(payStr(b['status']))),
                ]),
              ),
            ),
        ],
      ]),
    );
  }

  Widget _kv(String l, String v, Color c) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        FittedBox(fit: BoxFit.scaleDown, child: Text(v, style: TextStyle(color: c, fontWeight: FontWeight.w900, fontSize: 16.5))),
        Text(l, style: TextStyle(color: SM.a(Colors.white, .7), fontSize: 11.5)),
      ]);

  Widget _row(String l, String v, {bool big = false}) => Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(l, style: const TextStyle(color: SM.muted, fontSize: 11.8, fontWeight: FontWeight.w700)),
          const SizedBox(height: 2),
          Text(v.isEmpty ? '—' : v, style: TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: big ? 21 : 15, letterSpacing: big ? 1.2 : 0)),
        ]),
      );

  Widget _picker(String label, int value, List<Map<String, dynamic>> items, ValueChanged<int> on) {
    final ok = items.any((x) => payInt(x['id']) == value);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      decoration: BoxDecoration(color: SM.a(Colors.white, .06), borderRadius: BorderRadius.circular(16), border: Border.all(color: SM.glassLine)),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<int>(
          value: ok ? value : null,
          isExpanded: true,
          dropdownColor: SM.sheet,
          iconEnabledColor: SM.muted,
          hint: Text(label, style: const TextStyle(color: SM.muted)),
          style: const TextStyle(color: SM.text, fontWeight: FontWeight.w700, fontSize: 14),
          items: [for (final x in items) DropdownMenuItem(value: payInt(x['id']), child: Text(payStr(x['name']), overflow: TextOverflow.ellipsis))],
          onChanged: (v) {
            if (v != null && v != value) on(v);
          },
        ),
      ),
    );
  }
}
