// flutter_color_settings_screen.dart
// Mirrors color_settings.php: edit the 11 colours of a result template.
//   * for one class's assigned template  (class + session + term + template) — only that class changes
//   * for ALL templates (scope all)       — the school-wide colours, applied to every assignment
// Students see these colours on their results straight away. "Reset" only refills the form (like the website);
// nothing is stored until Save.
// API: https://schoolsmirror.com/flutter_result_tools.php (colors_get / colors_save) — needs flutter_result_tools_api.dart

import 'dart:convert';
import 'package:flutter/material.dart';
import 'flutter_result_common.dart';
import 'flutter_result_tools_api.dart';

class FlutterColorSettingsScreen extends StatefulWidget {
  final String? token;
  final bool applyToAll;
  final int classId, sessionId, termId;
  final String templateKey;
  const FlutterColorSettingsScreen({super.key, this.token, this.applyToAll = false, this.classId = 0, this.sessionId = 0, this.termId = 0, this.templateKey = ''});

  @override
  State<FlutterColorSettingsScreen> createState() => _FlutterColorSettingsScreenState();
}

const List<List<String>> _fields = [
  ['primary_color', 'Primary colour', 'Header and main accents'],
  ['secondary_color', 'Secondary colour', 'Table header and titles'],
  ['accent_color', 'Accent colour', 'Highlights and markers'],
  ['text_dark', 'Dark text', 'Main text'],
  ['text_light', 'Light text', 'Labels and captions'],
  ['background', 'Background', 'Page and striped rows'],
  ['card_bg', 'Card background', 'Report card paper'],
  ['border_color', 'Border colour', 'Lines and outlines'],
  ['success_color', 'Success (good scores)', '70 and above'],
  ['warning_color', 'Warning (average scores)', '50 to 69'],
  ['danger_color', 'Danger (low scores)', 'Below 50'],
];

class _FlutterColorSettingsScreenState extends State<FlutterColorSettingsScreen> {
  String? _token;
  bool _loading = true, _saving = false;
  String? _error;
  Map<String, Color> _colors = {}, _saved = {}, _defaults = {};
  Map<String, dynamic> _info = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Map<String, Color> _parse(dynamic v) {
    final out = <String, Color>{};
    toolsMap(v).forEach((k, c) {
      final col = toolsParseColor('$c');
      if (col != null) out[k] = col;
    });
    return out;
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final t = await toolsToken(widget.token);
      _token = t;
      final r = await ToolsApi.call(t, 'colors_get', _selector());
      if (r['success'] != true) throw Exception(r['message'] ?? 'Could not load the colours');
      final d = toolsMap(r['data']);
      if (!mounted) return;
      setState(() {
        _colors = _parse(d['colors']);
        _saved = Map.of(_colors);
        _defaults = _parse(d['defaults']);
        _info = toolsMap(d['info']);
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

  Map<String, String> _selector() => widget.applyToAll
      ? {'scope': 'all'}
      : {'class_id': '${widget.classId}', 'session_id': '${widget.sessionId}', 'term_id': '${widget.termId}', 'template_key': widget.templateKey};

  bool get _dirty => _fields.any((f) => _colors[f[0]] != _saved[f[0]]);

  Color _c(String k) => _colors[k] ?? Colors.grey;

  String _hex(Color c) => '#${(c.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    final r = await ToolsApi.call(_token!, 'colors_save', {..._selector(), 'colors': jsonEncode({for (final f in _fields) f[0]: _hex(_c(f[0]))})});
    if (!mounted) return;
    setState(() => _saving = false);
    _toast('${r['message'] ?? ''}', error: r['success'] != true);
    if (r['success'] == true) setState(() => _saved = Map.of(_colors));
  }

  void _toast(String m, {bool error = false}) => toolsToast(context, m, error: error);

  Future<void> _edit(String key, String label) async {
    final c = await showDialog<Color>(context: context, builder: (_) => _ColorDialog(title: label, initial: _c(key)));
    if (c != null) setState(() => _colors[key] = c);
  }

  Future<bool> _leave() async {
    if (!_dirty) return true;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Discard changes?'),
        content: const Text('Your colour changes have not been saved.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep editing')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), child: const Text('Discard')),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: !_dirty,
      onPopInvokedWithResult: (didPop, _) async {
        if (didPop) return;
        if (await _leave() && mounted) Navigator.of(context).pop();
      },
      child: Theme(
        data: resultLightTheme(),
        child: Scaffold(
          backgroundColor: kRBg,
          appBar: AppBar(
            elevation: 0,
            foregroundColor: Colors.white,
            surfaceTintColor: Colors.transparent,
            flexibleSpace: Container(decoration: const BoxDecoration(gradient: kRPurpleGradient)),
            title: Text(widget.applyToAll ? 'Colours – All Templates' : 'Colour Settings', style: const TextStyle(fontWeight: FontWeight.w800)),
            actions: [
              if (!widget.applyToAll)
                IconButton(
                  tooltip: 'Colours for all templates',
                  icon: const Icon(Icons.select_all),
                  onPressed: () async {
                    if (!await _leave() || !mounted) return;
                    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => FlutterColorSettingsScreen(token: _token, applyToAll: true)));
                    if (mounted) _load();
                  },
                ),
            ],
          ),
          bottomNavigationBar: _loading || _error != null ? null : _bar(),
          body: _loading
              ? const Center(child: CircularProgressIndicator(color: kRPrimary))
              : _error != null
                  ? Center(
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
                    )
                  : _body(),
        ),
      ),
    );
  }

  Widget _bar() => SafeArea(
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
          decoration: BoxDecoration(color: Colors.white, boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.1), blurRadius: 12, offset: const Offset(0, -3))]),
          child: Row(children: [
            OutlinedButton.icon(
              onPressed: () => setState(() => _colors = Map.of(_defaults)),
              icon: const Icon(Icons.restart_alt),
              label: const Text('Reset'),
              style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: ElevatedButton.icon(
                onPressed: (_saving || !_dirty) ? null : _save,
                style: ElevatedButton.styleFrom(backgroundColor: kRGreen, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.save),
                label: Text(widget.applyToAll ? 'Save for all templates' : 'Save colours', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ),
          ]),
        ),
      );

  Widget _body() {
    final sub = widget.applyToAll ? 'Applies to every template and class' : '${_info['class_name']}  •  ${_info['session_name']}  •  ${_info['term_name']}';
    return ListView(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(gradient: kRPurpleGradient, borderRadius: BorderRadius.circular(12)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('${_info['template_name'] ?? ''}', style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.w800)),
            const SizedBox(height: 3),
            Text(sub, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ]),
        ),
        if (widget.applyToAll)
          Container(
            margin: const EdgeInsets.only(top: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: const Color(0xFFFFF4E0), borderRadius: BorderRadius.circular(12), border: Border.all(color: const Color(0xFFF39C12).withOpacity(0.5))),
            child: const Row(children: [
              Icon(Icons.info_outline, color: Color(0xFFF39C12)),
              SizedBox(width: 10),
              Expanded(child: Text('Saving replaces the colours of every class that already has a template.', style: TextStyle(fontSize: 13))),
            ]),
          ),
        const SizedBox(height: 12),
        _preview(),
        const SizedBox(height: 12),
        Container(
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
          child: Column(children: [
            for (var i = 0; i < _fields.length; i++) ...[
              ListTile(
                onTap: () => _edit(_fields[i][0], _fields[i][1]),
                leading: Container(width: 36, height: 36, decoration: BoxDecoration(color: _c(_fields[i][0]), shape: BoxShape.circle, border: Border.all(color: Colors.black26))),
                title: Text(_fields[i][1], style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14.5)),
                subtitle: Text('${_fields[i][2]}  ·  ${_hex(_c(_fields[i][0]))}', style: const TextStyle(fontSize: 12, color: kRMuted)),
                trailing: const Icon(Icons.edit, size: 18, color: kRMuted),
              ),
              if (i < _fields.length - 1) const Divider(height: 1, indent: 64),
            ],
          ]),
        ),
      ],
    );
  }

  /// small report card drawn with the colours being edited
  Widget _preview() {
    Widget cell(String t, {bool head = false, Color? color, bool bold = false}) =>
        Expanded(child: Padding(padding: const EdgeInsets.symmetric(vertical: 7, horizontal: 6), child: Text(t, style: TextStyle(fontSize: 11.5, fontWeight: head || bold ? FontWeight.w800 : FontWeight.w500, color: head ? Colors.white : (color ?? _c('text_dark'))))));
    return Container(
      decoration: BoxDecoration(color: _c('card_bg'), borderRadius: BorderRadius.circular(14), border: Border.all(color: _c('border_color')), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.08), blurRadius: 10, offset: const Offset(0, 3))]),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(gradient: LinearGradient(colors: [_c('primary_color'), _c('secondary_color')])),
          child: const Column(children: [
            Text('SCHOOL NAME', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 14)),
            SizedBox(height: 2),
            Text('REPORT CARD  ·  Preview', style: TextStyle(color: Colors.white70, fontSize: 11)),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(children: [
            Container(width: 4, height: 34, decoration: BoxDecoration(color: _c('accent_color'), borderRadius: BorderRadius.circular(3))),
            const SizedBox(width: 10),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Student Name', style: TextStyle(fontWeight: FontWeight.w900, color: _c('text_dark'))),
              Text('Class · Term · Session', style: TextStyle(fontSize: 11.5, color: _c('text_light'))),
            ])),
          ]),
        ),
        Container(color: _c('secondary_color'), child: Row(children: [cell('Subject', head: true), cell('Total', head: true), cell('Grade', head: true)])),
        Container(color: _c('card_bg'), child: Row(children: [cell('Mathematics', bold: true), cell('82', bold: true, color: _c('success_color')), cell('A', bold: true, color: _c('success_color'))])),
        Container(color: _c('background'), child: Row(children: [cell('English', bold: true), cell('58', bold: true, color: _c('warning_color')), cell('C', bold: true, color: _c('warning_color'))])),
        Container(color: _c('card_bg'), child: Row(children: [cell('Biology', bold: true), cell('41', bold: true, color: _c('danger_color')), cell('F', bold: true, color: _c('danger_color'))])),
        Container(height: 1, color: _c('border_color')),
        Padding(padding: const EdgeInsets.all(10), child: Text('Preview of the result card', textAlign: TextAlign.center, style: TextStyle(fontSize: 11, color: _c('text_light')))),
      ]),
    );
  }
}

// ═════════════════════════════ colour picker ═════════════════════════════
class _ColorDialog extends StatefulWidget {
  final String title;
  final Color initial;
  const _ColorDialog({required this.title, required this.initial});

  @override
  State<_ColorDialog> createState() => _ColorDialogState();
}

class _ColorDialogState extends State<_ColorDialog> {
  static const _presets = [
    '#3498db', '#2c3e50', '#e74c3c', '#27ae60', '#f39c12', '#c0392b', '#8e44ad', '#16a085', '#2980b9', '#d35400', '#34495e', '#e84393',
    '#0a1929', '#1e3a8a', '#065f46', '#7c2d12', '#ffffff', '#ecf0f1', '#bdc3c7', '#95a5a6', '#6c757d', '#212529', '#fff4e0', '#f0f4ff',
  ];
  late double _r = widget.initial.red.toDouble(), _g = widget.initial.green.toDouble(), _b = widget.initial.blue.toDouble();
  late final TextEditingController _hex = TextEditingController(text: _toHex());

  Color get _color => Color.fromARGB(255, _r.round(), _g.round(), _b.round());
  String _toHex() => '#${(_color.value & 0xFFFFFF).toRadixString(16).padLeft(6, '0')}';

  @override
  void dispose() {
    _hex.dispose();
    super.dispose();
  }

  void _setColor(Color c) => setState(() {
        _r = c.red.toDouble();
        _g = c.green.toDouble();
        _b = c.blue.toDouble();
        _hex.text = _toHex();
      });

  void _slider() => setState(() => _hex.text = _toHex());

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.title),
      content: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Container(height: 54, decoration: BoxDecoration(color: _color, borderRadius: BorderRadius.circular(12), border: Border.all(color: Colors.black26))),
          const SizedBox(height: 12),
          TextField(
            controller: _hex,
            maxLength: 7,
            decoration: const InputDecoration(labelText: 'Hex colour', counterText: '', border: OutlineInputBorder()),
            onChanged: (v) {
              final c = toolsParseColor(v);
              if (c != null) {
                setState(() {
                  _r = c.red.toDouble();
                  _g = c.green.toDouble();
                  _b = c.blue.toDouble();
                });
              }
            },
          ),
          _slide('R', _r, Colors.red, (v) { _r = v; _slider(); }),
          _slide('G', _g, Colors.green, (v) { _g = v; _slider(); }),
          _slide('B', _b, Colors.blue, (v) { _b = v; _slider(); }),
          const SizedBox(height: 6),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final h in _presets)
              GestureDetector(
                onTap: () => _setColor(toolsParseColor(h)!),
                child: Container(width: 30, height: 30, decoration: BoxDecoration(color: toolsParseColor(h), shape: BoxShape.circle, border: Border.all(color: Colors.black26))),
              ),
          ]),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        ElevatedButton(onPressed: () => Navigator.pop(context, _color), child: const Text('Use colour')),
      ],
    );
  }

  Widget _slide(String l, double v, Color c, ValueChanged<double> on) => Row(children: [
        SizedBox(width: 16, child: Text(l, style: const TextStyle(fontWeight: FontWeight.w800))),
        Expanded(child: Slider(value: v, min: 0, max: 255, activeColor: c, onChanged: on)),
      ]);
}
