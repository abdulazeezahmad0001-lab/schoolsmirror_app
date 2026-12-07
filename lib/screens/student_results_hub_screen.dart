// student_results_hub_screen.dart
// "My Results": every published result of the student, grouped by session.
//   * a result the student has already unlocked opens again with NO serial number and NO PIN (and costs nothing)
//   * a new result asks for the Serial PIN and PIN as normal; after that it stays unlocked
// The list is kept for offline use.
// API: https://schoolsmirror.com/flutter_student_result.php — needs student_result_api.dart, student_result_view_screen.dart

import 'package:flutter/material.dart';
import 'sm_ui.dart';
import 'student_api.dart' show StudentCache;
import 'student_result_api.dart';
import 'student_result_view_screen.dart';

class StudentResultsHubScreen extends StatefulWidget {
  final String token;
  const StudentResultsHubScreen({super.key, required this.token});

  @override
  State<StudentResultsHubScreen> createState() => _StudentResultsHubScreenState();
}

class _StudentResultsHubScreenState extends State<StudentResultsHubScreen> {
  static const _cacheKey = 'results_overview';
  bool _loading = true, _offline = false;
  String? _error;
  Map<String, dynamic> _d = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await SrApi.call(widget.token, 'overview');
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
        _error = c is Map ? null : 'No internet connection and nothing saved yet.';
        _loading = false;
      });
      return;
    }
    setState(() {
      _error = srStr(r['message']);
      _loading = false;
    });
  }

  void _toast(String m, {bool error = false}) {
    if (!mounted) return;
    smToast(context, m, kind: error ? SmKind.error : SmKind.success);
  }

  Future<void> _open(Map<String, dynamic> item) async {
    if (item['unlocked'] == true) {
      await _view(item);
      return;
    }
    if (_offline) {
      _toast('Connect to the internet to unlock a new result.', error: true);
      return;
    }
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _PinSheet(token: widget.token, item: item),
    );
    if (ok == true) {
      await _load();
      if (!mounted) return;
      await _view({...item, 'unlocked': true});
    }
  }

  Future<void> _view(Map<String, dynamic> item) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => StudentResultViewScreen(token: widget.token, sessionId: srInt(item['session_id']), termId: srInt(item['term_id']), title: '${item['term_name']} · ${item['session_name']}'),
    ));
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
                const Expanded(child: Text('My Results', style: TextStyle(color: SM.text, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4))),
                SmIconBtn(icon: Icons.refresh_rounded, onTap: () {
                  setState(() => _loading = true);
                  _load();
                }),
              ]),
            ),
            Expanded(child: _loading ? const Center(child: SmLogoLoader(size: 110, label: 'Loading results…')) : (_error != null ? _errorBox() : _content())),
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
    final items = srMaps(_d['items']);
    // group by session, keeping the server order (newest first)
    final groups = <String, List<Map<String, dynamic>>>{};
    for (final i in items) {
      groups.putIfAbsent(srStr(i['session_name']), () => []).add(i);
    }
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
            child: const Row(children: [Icon(Icons.wifi_off_rounded, color: SM.amber, size: 20), SizedBox(width: 10), Expanded(child: Text("You're offline — results you opened before still work.", style: TextStyle(color: SM.text, fontSize: 13)))]),
          ),
        SmGlass(
          radius: 24,
          padding: const EdgeInsets.all(16),
          child: Row(children: [
            const Icon(Icons.lock_open_rounded, color: SM.cyan, size: 26),
            const SizedBox(width: 12),
            const Expanded(child: Text('Results you have already opened stay open — no PIN needed. A new result asks for the Serial PIN and PIN once.', style: TextStyle(color: SM.muted, fontSize: 12.8, height: 1.4))),
          ]),
        ),
        const SizedBox(height: 16),
        if (items.isEmpty)
          const SmGlass(
            radius: 24,
            padding: EdgeInsets.all(30),
            child: Column(children: [
              Icon(Icons.description_outlined, size: 44, color: SM.faint),
              SizedBox(height: 10),
              Text('No result has been published for you yet.', textAlign: TextAlign.center, style: TextStyle(color: SM.muted, fontWeight: FontWeight.w700)),
            ]),
          )
        else
          for (final g in groups.entries) ...[
            Padding(padding: const EdgeInsets.fromLTRB(4, 4, 4, 8), child: Text(g.key, style: const TextStyle(color: SM.text, fontSize: 16, fontWeight: FontWeight.w800))),
            for (final i in g.value) _row(i),
            const SizedBox(height: 8),
          ],
      ]),
    );
  }

  Widget _row(Map<String, dynamic> i) {
    final open = i['unlocked'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SmGlass(
        radius: 22,
        padding: const EdgeInsets.all(14),
        onTap: () => _open(i),
        child: Row(children: [
          Container(
            width: 46,
            height: 46,
            decoration: BoxDecoration(color: SM.a(open ? SM.cyan : SM.amber, .16), borderRadius: BorderRadius.circular(14)),
            child: Icon(open ? Icons.description_rounded : Icons.lock_rounded, color: open ? SM.cyan : SM.amber),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(srStr(i['term_name']), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 16)),
              const SizedBox(height: 2),
              Text(open ? 'Unlocked · tap to open' : 'Locked · PIN needed', style: const TextStyle(color: SM.muted, fontSize: 12.5)),
            ]),
          ),
          SmPill(open ? 'Open' : 'Enter PIN', color: open ? SM.cyan : SM.amber),
        ]),
      ),
    );
  }
}

// ═════════════════════════════ PIN sheet ═════════════════════════════
class _PinSheet extends StatefulWidget {
  final String token;
  final Map<String, dynamic> item;
  const _PinSheet({required this.token, required this.item});

  @override
  State<_PinSheet> createState() => _PinSheetState();
}

class _PinSheetState extends State<_PinSheet> {
  final _serial = TextEditingController();
  final _pin = TextEditingController();
  bool _busy = false, _show = false;
  String? _err;

  @override
  void dispose() {
    _serial.dispose();
    _pin.dispose();
    super.dispose();
  }

  Future<void> _go() async {
    if (_serial.text.trim().isEmpty || _pin.text.trim().isEmpty) {
      setState(() => _err = 'Enter both the Serial PIN and the PIN.');
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    final r = await SrApi.call(widget.token, 'unlock', {
      'session_id': '${widget.item['session_id']}',
      'term_id': '${widget.item['term_id']}',
      'serial_pin': _serial.text.trim(),
      'pin': _pin.text.trim(),
    });
    if (!mounted) return;
    if (r['success'] == true) {
      Navigator.pop(context, true);
    } else {
      setState(() {
        _busy = false;
        _err = srStr(r['message']);
      });
    }
  }

  InputDecoration _dec(String label, {Widget? suffix}) => InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(color: SM.muted),
        filled: true,
        fillColor: SM.a(Colors.white, .06),
        suffixIcon: suffix,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: SM.glassLine)),
        enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: SM.glassLine)),
        focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: SM.cyan, width: 1.6)),
      );

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        decoration: const BoxDecoration(color: SM.sheet, borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        padding: const EdgeInsets.fromLTRB(22, 14, 22, 24),
        child: SafeArea(
          top: false,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: SM.a(Colors.white, .2), borderRadius: BorderRadius.circular(10)))),
            const SizedBox(height: 16),
            Text('${widget.item['term_name']} · ${widget.item['session_name']}', style: const TextStyle(color: SM.text, fontSize: 18, fontWeight: FontWeight.w800)),
            const SizedBox(height: 4),
            const Text('Enter the Serial PIN and PIN from your result scratch card. You only need to do this once for this result.', style: TextStyle(color: SM.muted, fontSize: 12.8, height: 1.4)),
            const SizedBox(height: 16),
            TextField(controller: _serial, style: const TextStyle(color: SM.text), textCapitalization: TextCapitalization.characters, decoration: _dec('Serial PIN')),
            const SizedBox(height: 12),
            TextField(
              controller: _pin,
              obscureText: !_show,
              style: const TextStyle(color: SM.text),
              decoration: _dec('PIN', suffix: IconButton(onPressed: () => setState(() => _show = !_show), icon: Icon(_show ? Icons.visibility_off_rounded : Icons.visibility_rounded, color: SM.muted))),
              onSubmitted: (_) => _go(),
            ),
            if (_err != null) Padding(padding: const EdgeInsets.only(top: 12), child: Text(_err!, style: const TextStyle(color: SM.rose, fontSize: 13, height: 1.35))),
            const SizedBox(height: 18),
            SmButton(label: _busy ? 'Checking…' : 'Unlock & open result', icon: Icons.lock_open_rounded, onTap: _busy ? null : _go),
          ]),
        ),
      ),
    );
  }
}
