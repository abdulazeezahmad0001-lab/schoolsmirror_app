// lib/screens/flutter_vote_screen.dart — Vote portal (mirrors vote.php)
// settings (price per vote, deadline, notice, on/off), participants (teachers) with live vote counts, payments.

import 'package:flutter/material.dart';
import 'sm_api.dart';
import 'sm_ui.dart';

class FlutterVoteScreen extends StatefulWidget {
  final String token;
  const FlutterVoteScreen({super.key, required this.token});

  @override
  State<FlutterVoteScreen> createState() => _FlutterVoteScreenState();
}

class _FlutterVoteScreenState extends State<FlutterVoteScreen> {
  final _api = SmApi('flutter_vote');
  bool _loading = true, _saving = false;
  String? _error;
  int _tab = 0;

  Map<String, dynamic>? _settings;
  List<Map<String, dynamic>> _participants = [], _teachers = [], _payments = [];
  Map<String, dynamic> _totals = {};
  double _charge = 5;

  final _price = TextEditingController();
  final _notice = TextEditingController();
  DateTime? _deadline;
  bool _active = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _price.dispose();
    _notice.dispose();
    super.dispose();
  }

  Future<void> _load() async {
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
    final s = d['settings'] is Map ? smMap(d['settings']) : null;
    setState(() {
      _settings = s;
      _participants = smMaps(d['participants']);
      _teachers = smMaps(d['teachers']);
      _payments = smMaps(d['payments']);
      _totals = smMap(d['totals']);
      _charge = smDouble(d['platform_charge']) ?? 5;
      if (s != null) {
        _price.text = (smDouble(s['price_per_vote']) ?? 0).toStringAsFixed(2);
        _notice.text = smStr(s['notice']);
        _deadline = DateTime.tryParse(smStr(s['deadline']).replaceFirst(' ', 'T'));
        _active = s['is_active'] == true;
      }
      _error = null;
      _loading = false;
    });
  }

  double get _receive => (double.tryParse(_price.text) ?? 0) - _charge;

  Future<void> _pickDeadline() async {
    final now = DateTime.now();
    final d = await showDatePicker(context: context, initialDate: _deadline ?? now.add(const Duration(days: 7)), firstDate: now.subtract(const Duration(days: 1)), lastDate: now.add(const Duration(days: 730)));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(_deadline ?? now));
    if (t == null) return;
    setState(() => _deadline = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  String _fmt(DateTime? d) {
    if (d == null) return 'Choose date and time';
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${d.day} ${m[d.month - 1]} ${d.year}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
  }

  Future<void> _save() async {
    final price = double.tryParse(_price.text.trim()) ?? 0;
    if (price < _charge) return smToast(context, 'The price must be at least ${smNaira(_charge)} (the platform charge).', kind: SmKind.error);
    if (_deadline == null) return smToast(context, 'Please choose the voting deadline.', kind: SmKind.error);
    FocusScope.of(context).unfocus();
    setState(() => _saving = true);
    final r = await _api.call(widget.token, 'update_settings', form: {
      'price_per_vote': '$price',
      'deadline': '${_deadline!.year}-${_deadline!.month.toString().padLeft(2, '0')}-${_deadline!.day.toString().padLeft(2, '0')} ${_deadline!.hour.toString().padLeft(2, '0')}:${_deadline!.minute.toString().padLeft(2, '0')}:00',
      'notice': _notice.text.trim(),
      'is_active': _active ? '1' : '0',
    });
    if (!mounted) return;
    setState(() => _saving = false);
    smToast(context, SmApi.isNet(r) ? 'No internet connection.' : smStr(r['message']), kind: r['success'] == true ? SmKind.success : SmKind.error);
    if (r['success'] == true) _load();
  }

  Future<void> _add() async {
    if (_settings == null) return smToast(context, 'Save the vote settings first, then add participants.', kind: SmKind.warn);
    final picked = await smSheet<Map<String, dynamic>>(context, (ctx) => _TeacherPicker(teachers: _teachers.where((t) => t['already'] != true).toList()));
    if (picked == null) return;
    final r = await _api.call(widget.token, 'add_participant', form: {'teacher_id': '${picked['user_id']}'});
    if (!mounted) return;
    smToast(context, smStr(r['message']), kind: r['success'] == true ? SmKind.success : SmKind.error);
    if (r['success'] == true) _load();
  }

  Future<void> _remove(Map<String, dynamic> p) async {
    final ok = await smConfirm(context, 'Remove participant?', 'Remove ${smStr(p['fullname'])} from the vote? Their votes stay in the records.', yes: 'Remove', destructive: true, icon: Icons.person_remove_rounded);
    if (ok != true) return;
    final r = await _api.call(widget.token, 'remove_participant', form: {'participant_id': '${p['id']}'});
    if (!mounted) return;
    smToast(context, smStr(r['message']), kind: r['success'] == true ? SmKind.success : SmKind.error);
    if (r['success'] == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: SM.bg1,
      body: SmBackground(
        child: SafeArea(
          child: Column(children: [
            SmTopBar(title: 'Vote portal', subtitle: 'Best teacher voting', onBack: () => Navigator.of(context).maybePop()),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Row(children: [
                Expanded(child: SmChoice(label: 'Overview', icon: Icons.dashboard_rounded, selected: _tab == 0, onTap: () => setState(() => _tab = 0))),
                const SizedBox(width: 8),
                Expanded(child: SmChoice(label: 'Teachers', icon: Icons.emoji_events_rounded, color: SM.orange, selected: _tab == 1, onTap: () => setState(() => _tab = 1))),
                const SizedBox(width: 8),
                Expanded(child: SmChoice(label: 'Payments', icon: Icons.payments_rounded, color: SM.green, selected: _tab == 2, onTap: () => setState(() => _tab = 2))),
              ]),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: SmLogoLoader(size: 100))
                  : _error != null
                      ? Center(child: Padding(padding: const EdgeInsets.all(24), child: SmGlass(radius: 26, padding: const EdgeInsets.all(22), child: Column(mainAxisSize: MainAxisSize.min, children: [const Icon(Icons.cloud_off_rounded, size: 46, color: SM.amber), const SizedBox(height: 10), Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: SM.text)), const SizedBox(height: 16), SmButton(label: 'Try again', onTap: () { setState(() => _loading = true); _load(); })]))))
                      : RefreshIndicator(color: SM.orange, backgroundColor: SM.sheet, onRefresh: _load, child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 40), children: [if (_tab == 0) ..._overview() else if (_tab == 1) ..._teachersTab() else ..._paymentsTab()])),
            ),
          ]),
        ),
      ),
    );
  }

  // ───────────────────────────── overview + settings ─────────────────────────────
  List<Widget> _overview() {
    final closed = _settings != null && _settings!['deadline_passed'] == true;
    final live = _settings != null && _active && !closed;
    return [
      Row(children: [
        _stat('Votes', '${smInt(_totals['votes']) ?? 0}', Icons.how_to_vote_rounded, SM.blueLight),
        const SizedBox(width: 10),
        _stat('Revenue', smNaira(smDouble(_totals['revenue']) ?? 0), Icons.payments_rounded, SM.green),
      ]),
      const SizedBox(height: 10),
      Row(children: [
        _stat('Platform charges', smNaira(smDouble(_totals['platform_charges']) ?? 0), Icons.account_balance_rounded, SM.amber),
        const SizedBox(width: 10),
        _stat('You receive', smNaira(smDouble(_totals['net']) ?? 0), Icons.savings_rounded, SM.orange),
      ]),
      const SizedBox(height: 14),
      SmGlass(
        radius: 22,
        padding: const EdgeInsets.all(14),
        color: SM.a(live ? SM.green : SM.rose, .10),
        border: SM.a(live ? SM.green : SM.rose, .45),
        child: Row(children: [
          Icon(live ? Icons.podcasts_rounded : Icons.block_rounded, color: live ? SM.green : SM.rose),
          const SizedBox(width: 12),
          Expanded(child: Text(_settings == null ? 'Voting is not set up yet. Fill in the settings below.' : (live ? 'Voting is OPEN until ${_fmt(_deadline)}' : (closed ? 'Voting CLOSED — the deadline has passed' : 'Voting is switched OFF')), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w700, height: 1.3))),
        ]),
      ),
      const SmSectionTitle('Vote settings'),
      SmGlass(
        radius: 26,
        padding: const EdgeInsets.all(18),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Price per vote (₦)', style: TextStyle(color: SM.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 6),
          TextField(controller: _price, keyboardType: const TextInputType.numberWithOptions(decimal: true), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 18), cursorColor: SM.orange, decoration: smInput('e.g. 50', icon: Icons.payments_rounded, accent: SM.orange), onChanged: (_) => setState(() {})),
          const SizedBox(height: 8),
          Text('Platform charge ${smNaira(_charge)} per vote  ·  You receive ${smNaira(_receive < 0 ? 0 : _receive)}', style: TextStyle(color: _receive < 0 ? SM.rose : SM.green, fontSize: 12.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          const Text('Voting deadline', style: TextStyle(color: SM.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 6),
          SmPress(
            onTap: _pickDeadline,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 17),
              decoration: BoxDecoration(color: SM.a(Colors.white, .07), borderRadius: BorderRadius.circular(16), border: Border.all(color: SM.glassLine)),
              child: Row(children: [const Icon(Icons.event_rounded, color: SM.muted, size: 20), const SizedBox(width: 12), Expanded(child: Text(_fmt(_deadline), style: TextStyle(color: _deadline == null ? SM.faint : SM.text, fontWeight: FontWeight.w700))), const Icon(Icons.edit_calendar_rounded, color: SM.orange, size: 20)]),
            ),
          ),
          const SizedBox(height: 16),
          const Text('Notice for voters', style: TextStyle(color: SM.muted, fontWeight: FontWeight.w700, fontSize: 12.5)),
          const SizedBox(height: 6),
          TextField(controller: _notice, minLines: 3, maxLines: 6, textCapitalization: TextCapitalization.sentences, style: const TextStyle(color: SM.text, height: 1.4), cursorColor: SM.orange, decoration: smInput('Shown to students before they vote', accent: SM.orange)),
          const SizedBox(height: 12),
          Row(children: [
            const Icon(Icons.power_settings_new_rounded, color: SM.muted, size: 20),
            const SizedBox(width: 10),
            const Expanded(child: Text('Voting is active', style: TextStyle(color: SM.text, fontWeight: FontWeight.w700))),
            Switch(value: _active, onChanged: (v) => setState(() => _active = v), activeColor: SM.green),
          ]),
          const SizedBox(height: 8),
          SmButton(label: 'Save settings', icon: Icons.save_rounded, gradient: SM.hot, glow: SM.orange, loading: _saving, onTap: _save),
        ]),
      ),
    ];
  }

  Widget _stat(String l, String v, IconData i, Color c) => Expanded(
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: SM.a(c, .12), borderRadius: BorderRadius.circular(22), border: Border.all(color: SM.a(c, .4))),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(i, color: c, size: 22),
            const SizedBox(height: 8),
            FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(v, style: TextStyle(color: c, fontSize: 21, fontWeight: FontWeight.w900))),
            Text(l, style: const TextStyle(color: SM.muted, fontSize: 12, fontWeight: FontWeight.w600)),
          ]),
        ),
      );

  // ───────────────────────────── participants ─────────────────────────────
  List<Widget> _teachersTab() {
    final maxV = _participants.fold<int>(1, (m, p) => (smInt(p['votes']) ?? 0) > m ? (smInt(p['votes']) ?? 0) : m);
    return [
      SmButton(label: 'Add teacher to the vote', icon: Icons.person_add_alt_1_rounded, onTap: _add),
      const SizedBox(height: 14),
      if (_participants.isEmpty)
        const Padding(padding: EdgeInsets.symmetric(vertical: 50), child: Column(children: [Icon(Icons.emoji_events_outlined, size: 56, color: SM.faint), SizedBox(height: 10), Text('No participants yet', style: TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 16)), SizedBox(height: 4), Text('Add the teachers students can vote for.', style: TextStyle(color: SM.muted))]))
      else
        for (final p in _participants)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: SmGlass(
              radius: 24,
              padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
              border: smInt(p['rank']) == 1 ? SM.a(SM.amber, .6) : null,
              glow: smInt(p['rank']) == 1 ? SM.amber : null,
              child: Row(children: [
                Container(width: 34, height: 34, alignment: Alignment.center, decoration: BoxDecoration(gradient: smInt(p['rank']) == 1 ? SM.hot : SM.brand, shape: BoxShape.circle), child: Text('${p['rank']}', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900))),
                const SizedBox(width: 10),
                SmAvatar(url: smStr(p['image_url']), name: smStr(p['fullname']), size: 46),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(smStr(p['fullname']), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 15, height: 1.2)),
                    const SizedBox(height: 6),
                    ClipRRect(borderRadius: BorderRadius.circular(8), child: LinearProgressIndicator(value: (smInt(p['votes']) ?? 0) / maxV, minHeight: 8, backgroundColor: SM.a(Colors.white, .08), color: smInt(p['rank']) == 1 ? SM.amber : SM.blueLight)),
                    const SizedBox(height: 4),
                    Text('${p['votes']} vote${p['votes'] == 1 ? '' : 's'}', style: const TextStyle(color: SM.muted, fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ]),
                ),
                IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline_rounded, color: SM.rose), onPressed: () => _remove(p)),
              ]),
            ),
          ),
    ];
  }

  // ───────────────────────────── payments ─────────────────────────────
  List<Widget> _paymentsTab() {
    if (_payments.isEmpty) {
      return const [Padding(padding: EdgeInsets.symmetric(vertical: 60), child: Column(children: [Icon(Icons.receipt_long_rounded, size: 56, color: SM.faint), SizedBox(height: 10), Text('No payments yet', style: TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 16)), SizedBox(height: 4), Text('Paid votes will appear here.', style: TextStyle(color: SM.muted))]))];
    }
    return [
      for (final p in _payments)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: SmGlass(
            radius: 22,
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(width: 42, height: 42, decoration: BoxDecoration(gradient: SM.mint, borderRadius: BorderRadius.circular(14)), child: const Icon(Icons.check_rounded, color: Colors.white)),
              const SizedBox(width: 12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(smStr(p['student_name']), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 14.5)),
                Text('voted for ${smStr(p['teacher_name'])}', style: const TextStyle(color: SM.muted, fontSize: 12.5)),
                Text('${smStr(p['idnumber'])} · ${smStr(p['date'])}', style: const TextStyle(color: SM.faint, fontSize: 11.5)),
              ])),
              Text(smNaira(smDouble(p['amount_paid']) ?? 0), style: const TextStyle(color: SM.green, fontWeight: FontWeight.w900, fontSize: 15)),
            ]),
          ),
        ),
    ];
  }
}

class _TeacherPicker extends StatefulWidget {
  final List<Map<String, dynamic>> teachers;
  const _TeacherPicker({required this.teachers});

  @override
  State<_TeacherPicker> createState() => _TeacherPickerState();
}

class _TeacherPickerState extends State<_TeacherPicker> {
  String _q = '';

  @override
  Widget build(BuildContext context) {
    final list = widget.teachers.where((t) => smStr(t['fullname']).toLowerCase().contains(_q.toLowerCase())).toList();
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: .8,
      maxChildSize: .95,
      minChildSize: .5,
      builder: (_, sc) => SmSheetFrame(
        title: 'Add a teacher',
        subtitle: '${widget.teachers.length} available',
        icon: Icons.person_add_alt_1_rounded,
        child: Column(children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 10), child: TextField(style: const TextStyle(color: SM.text, fontWeight: FontWeight.w600), cursorColor: SM.orange, decoration: smInput('Search teachers', icon: Icons.search_rounded, dense: true, accent: SM.orange), onChanged: (v) => setState(() => _q = v))),
          Expanded(
            child: list.isEmpty
                ? const Center(child: Text('No teachers to add', style: TextStyle(color: SM.muted)))
                : ListView.builder(
                    controller: sc,
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 20),
                    itemCount: list.length,
                    itemBuilder: (_, i) {
                      final t = list[i];
                      return Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: SmGlass(radius: 18, padding: const EdgeInsets.all(10), onTap: () => Navigator.pop(context, t), child: Row(children: [SmAvatar(url: smStr(t['image_url']), name: smStr(t['fullname']), size: 42), const SizedBox(width: 12), Expanded(child: Text(smStr(t['fullname']), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w700))), const Icon(Icons.add_circle_outline_rounded, color: SM.orange)])),
                      );
                    },
                  ),
          ),
        ]),
      ),
    );
  }
}
