// flutter_select_template_screen.dart
// Mirrors select_template.php: browse result templates, assign one to one or many classes for a
// session + term, see and remove the current assignments. No payment: every template can be assigned straight away.
// API: https://schoolsmirror.com/flutter_result_tools.php   (needs flutter_result_tools_api.dart, flutter_result_common.dart)

import 'package:flutter/material.dart';
import 'flutter_result_common.dart';
import 'flutter_color_settings_screen.dart';
import 'flutter_result_tools_api.dart';

class FlutterSelectTemplateScreen extends StatefulWidget {
  final String? token;
  const FlutterSelectTemplateScreen({super.key, this.token});

  @override
  State<FlutterSelectTemplateScreen> createState() => _FlutterSelectTemplateScreenState();
}

class _FlutterSelectTemplateScreenState extends State<FlutterSelectTemplateScreen> with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 2, vsync: this);
  String? _token;
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _templates = [];
  List<Map<String, dynamic>> _classes = [], _sessions = [], _terms = [];

  final List<Map<String, dynamic>> _assigned = [];
  int _total = 0;
  bool _hasMore = false, _moreLoading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = await toolsToken(widget.token);
      _token = t;
      final r = await Future.wait([
        ToolsApi.call(t, 'templates'),
        ToolsApi.call(t, 'options'),
        ToolsApi.call(t, 'assignments', {'offset': '0', 'limit': '10'}),
      ]);
      for (final x in r) {
        if (x['success'] != true) throw Exception(x['message'] ?? 'Failed to load');
      }
      final opt = toolsMap(r[1]['data']);
      final asg = toolsMap(r[2]['data']);
      if (!mounted) return;
      setState(() {
        _templates = toolsMaps(toolsMap(r[0]['data'])['templates']);
        _classes = toolsMaps(opt['classes']);
        _sessions = toolsMaps(opt['sessions']);
        _terms = toolsMaps(opt['terms']);
        _assigned
          ..clear()
          ..addAll(toolsMaps(asg['items']));
        _total = toolsInt(asg['total']);
        _hasMore = asg['has_more'] == true;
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

  Future<void> _reloadAssignments() async {
    final r = await ToolsApi.call(_token!, 'assignments', {'offset': '0', 'limit': '10'});
    if (!mounted || r['success'] != true) return;
    final d = toolsMap(r['data']);
    setState(() {
      _assigned
        ..clear()
        ..addAll(toolsMaps(d['items']));
      _total = toolsInt(d['total']);
      _hasMore = d['has_more'] == true;
    });
  }

  Future<void> _loadMore() async {
    if (_moreLoading || !_hasMore) return;
    setState(() => _moreLoading = true);
    final r = await ToolsApi.call(_token!, 'assignments', {'offset': '${_assigned.length}', 'limit': '10'});
    if (!mounted) return;
    if (r['success'] == true) {
      final d = toolsMap(r['data']);
      setState(() {
        _assigned.addAll(toolsMaps(d['items']));
        _hasMore = d['has_more'] == true;
      });
    } else {
      toolsToast(context, '${r['message'] ?? 'Could not load more'}', error: true);
    }
    setState(() => _moreLoading = false);
  }

  Future<void> _openAssign(Map<String, dynamic> tpl) async {
    if (_classes.isEmpty || _sessions.isEmpty || _terms.isEmpty) {
      toolsToast(context, 'Add at least one class, session and term first.', error: true);
      return;
    }
    final msg = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _AssignSheet(token: _token!, template: tpl, classes: _classes, sessions: _sessions, terms: _terms),
    );
    if (msg != null && mounted) {
      toolsToast(context, msg);
      await _reloadAssignments();
      _tabs.animateTo(1);
    }
  }

  Future<void> _remove(Map<String, dynamic> a) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove template?'),
        content: Text('Remove “${a['template_name']}” from ${a['class_name']} (${a['session_name']} – ${a['term_name']})?\nStudents will see the default result layout again.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), child: const Text('Remove')),
        ],
      ),
    );
    if (ok != true) return;
    final r = await ToolsApi.call(_token!, 'remove_assignment', {'id': '${a['id']}'});
    if (!mounted) return;
    toolsToast(context, '${r['message'] ?? ''}', error: r['success'] != true);
    if (r['success'] == true) await _reloadAssignments();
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
          title: const Text('Select Result Template', style: TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            IconButton(
              tooltip: 'Colours for all templates',
              icon: const Icon(Icons.palette_outlined),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => FlutterColorSettingsScreen(token: _token, applyToAll: true))),
            ),
            IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: _load),
          ],
          bottom: TabBar(
            controller: _tabs,
            indicatorColor: Colors.white,
            labelColor: Colors.white,
            unselectedLabelColor: Colors.white70,
            tabs: [const Tab(text: 'Templates'), Tab(text: 'Assignments ($_total)')],
          ),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: kRPrimary))
            : _error != null
                ? _errorBox()
                : TabBarView(controller: _tabs, children: [_templatesTab(), _assignmentsTab()]),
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

  Widget _templatesTab() {
    if (_templates.isEmpty) {
      return const Center(child: Text('No templates available yet.', style: TextStyle(color: kRMuted)));
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.builder(
        padding: const EdgeInsets.all(12),
        physics: const AlwaysScrollableScrollPhysics(),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: 260, mainAxisSpacing: 12, crossAxisSpacing: 12, childAspectRatio: 0.62),
        itemCount: _templates.length,
        itemBuilder: (_, i) => _templateCard(_templates[i]),
      ),
    );
  }

  Widget _templateCard(Map<String, dynamic> t) {
    final url = '${t['image_url'] ?? ''}';
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.07), blurRadius: 10, offset: const Offset(0, 3))]),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _openAssign(t),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(fit: StackFit.expand, children: [
              Container(
                color: const Color(0xFFF0F4FF),
                child: url.isEmpty
                    ? const Icon(Icons.description_outlined, size: 54, color: kRMuted)
                    : Image.network(url, fit: BoxFit.cover, alignment: Alignment.topCenter, errorBuilder: (_, __, ___) => const Icon(Icons.image_not_supported, size: 46, color: kRMuted)),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text('${t['name']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 14.5, color: kRText)),
          ),
          if ('${t['description'] ?? ''}'.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Text('${t['description']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11.5, color: kRMuted)),
            ),
          Padding(
            padding: const EdgeInsets.all(10),
            child: ElevatedButton.icon(
              onPressed: () => _openAssign(t),
              style: ElevatedButton.styleFrom(backgroundColor: kRPrimary, foregroundColor: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
              icon: const Icon(Icons.check_circle_outline, size: 16),
              label: const Text('Select'),
            ),
          ),
        ]),
      ),
    );
  }

  Widget _assignmentsTab() {
    if (_assigned.isEmpty) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('No template has been assigned yet.\nOpen the Templates tab and select one.', textAlign: TextAlign.center, style: TextStyle(color: kRMuted)),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: _reloadAssignments,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 40),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          for (final a in _assigned) _assignmentCard(a),
          if (_moreLoading) const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(color: kRPrimary))),
          if (_hasMore && !_moreLoading) Center(child: TextButton.icon(onPressed: _loadMore, icon: const Icon(Icons.expand_more), label: Text('Load more (${_assigned.length}/$_total)'))),
        ],
      ),
    );
  }

  Widget _assignmentCard(Map<String, dynamic> a) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
      child: Row(children: [
        Container(
          width: 44,
          height: 44,
          decoration: BoxDecoration(color: const Color(0xFFF0F4FF), borderRadius: BorderRadius.circular(12)),
          child: const Icon(Icons.palette_outlined, color: kRPrimary),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${a['class_name']}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15, color: kRText)),
            const SizedBox(height: 2),
            Text('${a['session_name']}  •  ${a['term_name']}', style: const TextStyle(fontSize: 12.5, color: kRMuted)),
            const SizedBox(height: 4),
            Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${a['template_name']}', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: kRPrimary)),
            ]),
          ]),
        ),
        IconButton(
          tooltip: 'Colours',
          onPressed: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => FlutterColorSettingsScreen(
              token: _token,
              classId: toolsInt(a['class_id']),
              sessionId: toolsInt(a['session_id']),
              termId: toolsInt(a['term_id']),
              templateKey: '${a['template_key']}',
            ),
          )),
          icon: const Icon(Icons.color_lens_outlined, color: kRPrimary),
        ),
        IconButton(tooltip: 'Remove', onPressed: () => _remove(a), icon: const Icon(Icons.delete_outline, color: Colors.red)),
      ]),
    );
  }
}

// ═════════════════════════════ assign sheet ═════════════════════════════
class _AssignSheet extends StatefulWidget {
  final String token;
  final Map<String, dynamic> template;
  final List<Map<String, dynamic>> classes, sessions, terms;
  const _AssignSheet({required this.token, required this.template, required this.classes, required this.sessions, required this.terms});

  @override
  State<_AssignSheet> createState() => _AssignSheetState();
}

class _AssignSheetState extends State<_AssignSheet> {
  final Set<int> _classIds = {};
  int? _sessionId, _termId;
  bool _replace = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    if (widget.sessions.isNotEmpty) _sessionId = toolsInt(widget.sessions.first['id']);
  }

  Future<void> _submit() async {
    if (_classIds.isEmpty || _sessionId == null || _termId == null) {
      toolsToast(context, 'Choose at least one class, a session and a term.', error: true);
      return;
    }
    setState(() => _busy = true);
    final r = await ToolsApi.call(widget.token, 'assign', {
      'template_key': '${widget.template['template_key']}',
      'class_ids': _classIds.join(','),
      'session_id': '$_sessionId',
      'term_id': '$_termId',
      'replace': _replace ? '1' : '0',
    });
    if (!mounted) return;
    if (r['success'] != true) {
      setState(() => _busy = false);
      toolsToast(context, '${r['message'] ?? 'Could not assign the template'}', error: true);
      return;
    }
    Navigator.pop(context, '${r['message']}');
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.88),
        decoration: const BoxDecoration(color: Colors.white, borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
        child: SafeArea(
          top: false,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 20),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Center(child: Container(width: 44, height: 5, decoration: BoxDecoration(color: Colors.black12, borderRadius: BorderRadius.circular(10)))),
              const SizedBox(height: 14),
              Text('${widget.template['name']}', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: kRText)),
              const SizedBox(height: 2),
              const SizedBox(height: 16),
              Row(children: [
                const Expanded(child: Text('Classes', style: TextStyle(fontWeight: FontWeight.w800, color: kRText))),
                TextButton(
                  onPressed: () => setState(() {
                    if (_classIds.length == widget.classes.length) {
                      _classIds.clear();
                    } else {
                      _classIds.addAll(widget.classes.map((c) => toolsInt(c['class_id'])));
                    }
                  }),
                  child: Text(_classIds.length == widget.classes.length ? 'Clear all' : 'Select all'),
                ),
              ]),
              Wrap(spacing: 8, runSpacing: 6, children: [
                for (final c in widget.classes)
                  FilterChip(
                    label: Text('${c['class_name']}'),
                    selected: _classIds.contains(toolsInt(c['class_id'])),
                    selectedColor: kRPrimary.withOpacity(0.18),
                    checkmarkColor: kRPrimary,
                    onSelected: (v) => setState(() => v ? _classIds.add(toolsInt(c['class_id'])) : _classIds.remove(toolsInt(c['class_id']))),
                  ),
              ]),
              const SizedBox(height: 14),
              DropdownButtonFormField<int>(
                value: _sessionId,
                decoration: const InputDecoration(labelText: 'Session', border: OutlineInputBorder()),
                items: [for (final s in widget.sessions) DropdownMenuItem(value: toolsInt(s['id']), child: Text('${s['session_name']}'))],
                onChanged: (v) => setState(() => _sessionId = v),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                value: _termId,
                decoration: const InputDecoration(labelText: 'Term', border: OutlineInputBorder()),
                items: [for (final t in widget.terms) DropdownMenuItem(value: toolsInt(t['id']), child: Text('${t['term_name']}'))],
                onChanged: (v) => setState(() => _termId = v),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _replace,
                onChanged: (v) => setState(() => _replace = v ?? false),
                title: const Text('Replace existing template', style: TextStyle(fontSize: 14)),
                subtitle: const Text('Classes that already have a template for this session and term will be switched.', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(height: 4),
              ElevatedButton.icon(
                onPressed: _busy ? null : _submit,
                style: ElevatedButton.styleFrom(backgroundColor: kRPrimary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                label: const Text('Assign Template', style: TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ),
      ),
    );
  }
}
