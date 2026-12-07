// student_vote_screen.dart
// Student — Vote Portal. Voting is free.
//   * the teachers the school put on the ballot are shown with their photos
//   * tap "Vote" on the teacher you want, confirm, and your vote is counted — one vote per student, final
//   * vote counts stay hidden while voting is open; when it closes the results are shown
// API: https://schoolsmirror.com/flutter_student_vote.php (overview / cast)

import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'sm_ui.dart';
import 'student_api.dart' show StudentCache;

const List<String> _voteUrls = [
  'https://schoolsmirror.com/flutter_student_vote',
  'https://schoolsmirror.com/flutter_student_vote.php',
];
int _voteIdx = 0;

Future<Map<String, dynamic>> _voteCall(String token, String action, [Map<String, String> fields = const {}]) async {
  final params = {'token': token, 'action': action, ...fields};
  for (var attempt = 0; attempt < _voteUrls.length; attempt++) {
    try {
      final res = await http
          .post(Uri.parse(_voteUrls[_voteIdx]).replace(queryParameters: params), headers: {'Content-Type': 'application/x-www-form-urlencoded; charset=utf-8'}, body: params)
          .timeout(const Duration(seconds: 30));
      final d = jsonDecode(res.body);
      if (d is Map) return Map<String, dynamic>.from(d);
      throw const FormatException('Unexpected server response');
    } catch (_) {
      if (_voteIdx < _voteUrls.length - 1) {
        _voteIdx++;
        continue;
      }
      return {'success': false, 'message': 'Network error. Check your connection and try again.'};
    }
  }
  return {'success': false, 'message': 'Network error. Check your connection and try again.'};
}

Map<String, dynamic> _m(dynamic v) => v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};
List<Map<String, dynamic>> _ms(dynamic v) => v is List ? v.whereType<Map>().map((m) => Map<String, dynamic>.from(m)).toList() : <Map<String, dynamic>>[];
String _s(dynamic v) => v == null ? '' : '$v';

class StudentVoteScreen extends StatefulWidget {
  final String token;
  const StudentVoteScreen({super.key, required this.token});

  @override
  State<StudentVoteScreen> createState() => _StudentVoteScreenState();
}

class _StudentVoteScreenState extends State<StudentVoteScreen> {
  static const _cacheKey = 'vote_overview';
  bool _loading = true, _offline = false, _busy = false;
  String? _error;
  Map<String, dynamic> _d = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final r = await _voteCall(widget.token, 'overview');
    if (!mounted) return;
    if (r['success'] == true) {
      final d = _m(r['data']);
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
    if (_s(r['message']).startsWith('Network error')) {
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
      _error = _s(r['message']);
      _loading = false;
    });
  }

  Future<void> _vote(Map<String, dynamic> p) async {
    if (_busy) return;
    if (_offline) {
      smToast(context, 'Connect to the internet to vote.', kind: SmKind.error);
      return;
    }
    final ok = await smConfirm(context, 'Vote for ${_s(p['fullname'])}?', 'You can vote only once and it cannot be changed afterwards.', yes: 'Vote', icon: Icons.how_to_vote_rounded);
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final r = await _voteCall(widget.token, 'cast', {'teacher_id': '${p['teacher_id']}'});
    if (!mounted) return;
    setState(() => _busy = false);
    smToast(context, _s(r['message']), kind: r['success'] == true ? SmKind.success : SmKind.error);
    _load();
  }

  String _when(String raw) {
    final d = DateTime.tryParse(raw.replaceFirst(' ', 'T'));
    if (d == null) return raw;
    const m = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
    final h = d.hour % 12 == 0 ? 12 : d.hour % 12;
    return '${d.day} ${m[d.month - 1]} ${d.year}, $h:${d.minute.toString().padLeft(2, '0')} ${d.hour < 12 ? 'AM' : 'PM'}';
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
                const Expanded(child: Text('Vote', style: TextStyle(color: SM.text, fontSize: 21, fontWeight: FontWeight.w800, letterSpacing: -.4))),
                SmIconBtn(icon: Icons.refresh_rounded, onTap: () {
                  setState(() => _loading = true);
                  _load();
                }),
              ]),
            ),
            Expanded(child: _loading ? const Center(child: SmLogoLoader(size: 110, label: 'Loading…')) : (_error != null ? _errorBox() : _content())),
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
    final hasPoll = _d['has_poll'] == true;
    final open = _d['open'] == true;
    final mine = _d['my_vote'] is Map ? _m(_d['my_vote']) : null;
    final parts = _ms(_d['participants']);
    final showResults = _d['show_results'] == true;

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
        if (!hasPoll)
          const SmGlass(
            radius: 24,
            padding: EdgeInsets.all(30),
            child: Column(children: [
              Icon(Icons.how_to_vote_outlined, size: 46, color: SM.faint),
              SizedBox(height: 10),
              Text('There is no vote going on right now.', textAlign: TextAlign.center, style: TextStyle(color: SM.muted, fontWeight: FontWeight.w700)),
            ]),
          )
        else ...[
          // poll banner
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(26),
              gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: open ? const [Color(0xFF6C4BD6), Color(0xFF4A2FA0), Color(0xFF2E1D6B)] : const [Color(0xFF475569), Color(0xFF334155), Color(0xFF1E293B)]),
              border: Border.all(color: SM.a(Colors.white, .18)),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const Icon(Icons.how_to_vote_rounded, color: Colors.white, size: 26),
                const SizedBox(width: 10),
                Expanded(child: Text(open ? 'Voting is open' : (_s(_d['closed_reason']).isEmpty ? 'Voting is closed' : _s(_d['closed_reason'])), style: const TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.w800))),
              ]),
              if (_s(_d['deadline']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(open ? 'Closes ${_when(_s(_d['deadline']))}' : 'Closed ${_when(_s(_d['deadline']))}', style: TextStyle(color: SM.a(Colors.white, .8), fontSize: 13))),
              if (_s(_d['notice']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 10), child: Text(_s(_d['notice']), style: TextStyle(color: SM.a(Colors.white, .92), fontSize: 13.5, height: 1.4))),
            ]),
          ),
          if (mine != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: SM.a(SM.green, .13), borderRadius: BorderRadius.circular(18), border: Border.all(color: SM.a(SM.green, .45))),
              child: Row(children: [
                const Icon(Icons.check_circle_rounded, color: SM.green),
                const SizedBox(width: 10),
                Expanded(child: Text('You voted for ${_s(mine['teacher_name'])}. Thank you!', style: const TextStyle(color: SM.text, fontWeight: FontWeight.w700, fontSize: 13.5))),
              ]),
            ),
          ],
          SmSectionTitle(showResults ? 'Results' : 'Teachers on the ballot'),
          if (parts.isEmpty)
            const SmGlass(radius: 22, padding: EdgeInsets.all(22), child: Text('No teachers have been added to the ballot yet.', textAlign: TextAlign.center, style: TextStyle(color: SM.muted))),
          for (final p in parts) _row(p, open: open, voted: mine != null, showResults: showResults),
        ],
      ]),
    );
  }

  Widget _row(Map<String, dynamic> p, {required bool open, required bool voted, required bool showResults}) {
    final isMine = p['voted'] == true;
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: SmGlass(
        radius: 22,
        padding: const EdgeInsets.all(14),
        border: isMine ? SM.green : null,
        child: Row(children: [
          if (showResults) SizedBox(width: 26, child: Text('${p['rank'] ?? ''}', style: const TextStyle(color: SM.muted, fontWeight: FontWeight.w900, fontSize: 15))),
          SmAvatar(url: _s(p['photo_url']), name: _s(p['fullname']), size: 52),
          const SizedBox(width: 14),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(_s(p['fullname']), style: const TextStyle(color: SM.text, fontWeight: FontWeight.w800, fontSize: 15.5)),
              if (showResults) Text('${p['votes'] ?? 0} vote${(p['votes'] ?? 0) == 1 ? '' : 's'}', style: const TextStyle(color: SM.muted, fontSize: 12.5)),
              if (isMine) const Padding(padding: EdgeInsets.only(top: 3), child: Text('Your vote', style: TextStyle(color: SM.green, fontWeight: FontWeight.w800, fontSize: 12))),
            ]),
          ),
          if (open && !voted)
            SmPress(
              onTap: _busy ? null : () => _vote(p),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
                decoration: BoxDecoration(gradient: SM.hot, borderRadius: BorderRadius.circular(16)),
                child: const Text('Vote', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w800)),
              ),
            )
          else if (isMine)
            const Icon(Icons.check_circle_rounded, color: SM.green, size: 28),
        ]),
      ),
    );
  }
}
