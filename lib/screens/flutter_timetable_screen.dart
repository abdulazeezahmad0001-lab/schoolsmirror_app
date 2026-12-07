// flutter_timetable_screen.dart
// Mirrors timetable.php: one timetable per class. Add / edit / delete lessons, show or hide a lesson from
// students, and copy a whole timetable to another class (handy when a class is promoted).
// Roles: portal admin, sub-admin, teacher.
// API: https://schoolsmirror.com/flutter_timetable.php   (needs flutter_timetable_api.dart, flutter_result_common.dart)

import 'package:flutter/material.dart';
import 'flutter_result_common.dart';
import 'flutter_timetable_api.dart';

class FlutterTimetableScreen extends StatefulWidget {
  final String? token;
  const FlutterTimetableScreen({super.key, this.token});

  @override
  State<FlutterTimetableScreen> createState() => _FlutterTimetableScreenState();
}

class _FlutterTimetableScreenState extends State<FlutterTimetableScreen> {
  String? _token;
  bool _loading = true;
  String? _error;

  List<Map<String, dynamic>> _classes = [], _teachers = [], _entries = [];
  int _classId = 0;
  int _day = ttTodayIndex();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load({int? classId, bool quiet = false}) async {
    if (!quiet) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final t = await ttToken(widget.token);
      _token = t;
      final r = await TtApi.call(t, 'overview', {if ((classId ?? _classId) > 0) 'class_id': '${classId ?? _classId}'});
      if (r['success'] != true) throw Exception(r['message'] ?? 'Failed to load the timetable');
      final d = ttMap(r['data']);
      if (!mounted) return;
      setState(() {
        _classes = ttMaps(d['classes']);
        _teachers = ttMaps(d['teachers']);
        _entries = ttMaps(d['entries']);
        _classId = ttInt(d['class_id']);
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      if (quiet) {
        _toast('$e'.replaceFirst('Exception: ', ''), error: true);
      } else {
        setState(() {
          _error = '$e'.replaceFirst('Exception: ', '');
          _loading = false;
        });
      }
    }
  }

  void _toast(String m, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(m), backgroundColor: error ? Colors.red : kRGreen, behavior: SnackBarBehavior.floating));
  }

  List<Map<String, dynamic>> _forDay(int i) => _entries.where((e) => e['day'] == ttDays[i]).toList();

  Future<void> _openForm([Map<String, dynamic>? entry]) async {
    if (_classId == 0) {
      _toast('Add a class first.', error: true);
      return;
    }
    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _EntrySheet(token: _token!, classId: _classId, teachers: _teachers, entry: entry, day: ttDays[_day]),
    );
    if (ok == true) {
      _toast(entry == null ? 'Timetable entry added.' : 'Timetable entry updated.');
      _load(quiet: true);
    }
  }

  Future<void> _action(String action, Map<String, dynamic> e) async {
    if (action == 'edit') return _openForm(e);
    if (action == 'delete') {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Delete this lesson?'),
          content: Text('${ttStr(e['subject']).isEmpty ? 'This lesson' : e['subject']} (${e['day']}, ${e['start_label']}) will be removed.'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: () => Navigator.pop(ctx, true), style: ElevatedButton.styleFrom(backgroundColor: Colors.red, foregroundColor: Colors.white), child: const Text('Delete')),
          ],
        ),
      );
      if (ok != true) return;
      final r = await TtApi.call(_token!, 'delete_entry', {'id': '${e['id']}'});
      _toast('${r['message'] ?? ''}', error: r['success'] != true);
    } else {
      final r = await TtApi.call(_token!, 'toggle_share', {'id': '${e['id']}'});
      _toast(r['success'] == true ? (e['shared'] == true ? 'Hidden from students.' : 'Now visible to students.') : '${r['message'] ?? ''}', error: r['success'] != true);
    }
    _load(quiet: true);
  }

  Future<void> _copy() async {
    final others = _classes.where((c) => ttInt(c['class_id']) != _classId).toList();
    if (others.isEmpty || _entries.isEmpty) {
      _toast(_entries.isEmpty ? 'This class has no lessons to copy.' : 'There is no other class to copy to.', error: true);
      return;
    }
    int? target;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setS) => AlertDialog(
          title: const Text('Copy timetable'),
          content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('Copy all ${_entries.length} lessons of ${_className(_classId)} to:'),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              value: target,
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'Target class', border: OutlineInputBorder()),
              items: [for (final c in others) DropdownMenuItem(value: ttInt(c['class_id']), child: Text(ttStr(c['class_name'])))],
              onChanged: (v) => setS(() => target = v),
            ),
            const SizedBox(height: 8),
            const Text('Lessons already in the target class are kept.', style: TextStyle(fontSize: 12, color: kRMuted)),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
            ElevatedButton(onPressed: target == null ? null : () => Navigator.pop(ctx, true), child: const Text('Copy')),
          ],
        ),
      ),
    );
    if (ok != true || target == null) return;
    final r = await TtApi.call(_token!, 'copy_timetable', {'from_class': '$_classId', 'to_class': '$target'});
    _toast('${r['message'] ?? ''}', error: r['success'] != true);
    if (r['success'] == true) _load(classId: target);
  }

  String _className(int id) {
    for (final c in _classes) {
      if (ttInt(c['class_id']) == id) return ttStr(c['class_name']);
    }
    return '';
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
          title: const Text('Timetable', style: TextStyle(fontWeight: FontWeight.w800)),
          actions: [
            IconButton(tooltip: 'Copy to another class', icon: const Icon(Icons.copy_all), onPressed: _loading ? null : _copy),
            IconButton(tooltip: 'Refresh', icon: const Icon(Icons.refresh), onPressed: () => _load()),
          ],
        ),
        floatingActionButton: _loading || _error != null
            ? null
            : FloatingActionButton.extended(onPressed: () => _openForm(), backgroundColor: kRPrimary, foregroundColor: Colors.white, icon: const Icon(Icons.add), label: const Text('Add lesson')),
        body: _loading
            ? const Center(child: CircularProgressIndicator(color: kRPrimary))
            : _error != null
                ? _errorBox()
                : _body(),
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
            ElevatedButton.icon(onPressed: () => _load(), icon: const Icon(Icons.refresh), label: const Text('Retry')),
          ]),
        ),
      );

  Widget _body() {
    if (_classes.isEmpty) {
      return const Center(child: Padding(padding: EdgeInsets.all(24), child: Text('No classes yet. Add a class first, then build its timetable.', textAlign: TextAlign.center, style: TextStyle(color: kRMuted))));
    }
    final day = _forDay(_day);
    final shared = _entries.where((e) => e['shared'] == true).length;
    return RefreshIndicator(
      onRefresh: () => _load(quiet: true),
      child: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 100),
        physics: const AlwaysScrollableScrollPhysics(),
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              DropdownButtonFormField<int>(
                value: _classId == 0 ? null : _classId,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Class', border: OutlineInputBorder()),
                items: [
                  for (final c in _classes)
                    DropdownMenuItem(value: ttInt(c['class_id']), child: Text('${c['class_name']}  ·  ${c['student_count']} student${ttInt(c['student_count']) == 1 ? '' : 's'}')),
                ],
                onChanged: (v) {
                  if (v != null) _load(classId: v);
                },
              ),
              const SizedBox(height: 10),
              Text('${_entries.length} lesson${_entries.length == 1 ? '' : 's'}  ·  $shared visible to students', style: const TextStyle(color: kRMuted, fontSize: 13)),
            ]),
          ),
          const SizedBox(height: 12),
          SizedBox(
            height: 44,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              itemCount: ttDays.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, i) {
                final n = _forDay(i).length;
                return ChoiceChip(
                  label: Text('${ttDays[i].substring(0, 3)}${n > 0 ? ' ($n)' : ''}'),
                  selected: _day == i,
                  selectedColor: kRPrimary,
                  labelStyle: TextStyle(color: _day == i ? Colors.white : kRText, fontWeight: FontWeight.w700),
                  onSelected: (_) => setState(() => _day = i),
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          if (day.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 40),
              child: Column(children: [
                const Icon(Icons.event_busy, size: 52, color: kRMuted),
                const SizedBox(height: 8),
                Text('No lessons on ${ttDays[_day]}', style: const TextStyle(color: kRMuted, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                const Text('Tap “Add lesson” to create one.', style: TextStyle(color: kRMuted, fontSize: 12.5)),
              ]),
            )
          else
            for (final e in day) _card(e),
        ],
      ),
    );
  }

  Widget _card(Map<String, dynamic> e) {
    final c = ttColor(e['color'], kRPrimary);
    final shared = e['shared'] == true;
    final subject = ttStr(e['subject']).isEmpty ? 'Untitled lesson' : ttStr(e['subject']);
    final meta = [if (ttStr(e['teacher']).isNotEmpty) ttStr(e['teacher']), if (ttStr(e['room']).isNotEmpty) 'Room ${e['room']}'].join('  ·  ');
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12), boxShadow: [BoxShadow(color: Colors.black.withOpacity(0.06), blurRadius: 8, offset: const Offset(0, 2))]),
      clipBehavior: Clip.antiAlias,
      child: IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(width: 6, color: c),
          Expanded(
            child: InkWell(
              onTap: () => _openForm(e),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 4, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${e['start_label']} – ${e['end_label']}', style: TextStyle(color: c, fontWeight: FontWeight.w800, fontSize: 12.5)),
                  const SizedBox(height: 3),
                  Text(subject, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16, color: kRText)),
                  if (meta.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 2), child: Text(meta, style: const TextStyle(fontSize: 12.5, color: kRMuted))),
                  if (ttStr(e['notes']).isNotEmpty) Padding(padding: const EdgeInsets.only(top: 4), child: Text('${e['notes']}', maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12, color: kRMuted))),
                  const SizedBox(height: 6),
                  Row(children: [
                    Icon(shared ? Icons.visibility : Icons.visibility_off, size: 14, color: shared ? kRGreen : Colors.grey),
                    const SizedBox(width: 4),
                    Text(shared ? 'Visible to students' : 'Hidden from students', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700, color: shared ? kRGreen : Colors.grey)),
                  ]),
                ]),
              ),
            ),
          ),
          PopupMenuButton<String>(
            onSelected: (v) => _action(v, e),
            itemBuilder: (_) => [
              const PopupMenuItem(value: 'edit', child: ListTile(dense: true, leading: Icon(Icons.edit_outlined), title: Text('Edit'))),
              PopupMenuItem(value: 'share', child: ListTile(dense: true, leading: Icon(shared ? Icons.visibility_off : Icons.visibility), title: Text(shared ? 'Hide from students' : 'Show to students'))),
              const PopupMenuItem(value: 'delete', child: ListTile(dense: true, leading: Icon(Icons.delete_outline, color: Colors.red), title: Text('Delete', style: TextStyle(color: Colors.red)))),
            ],
          ),
        ]),
      ),
    );
  }
}

// ═════════════════════════════ add / edit sheet ═════════════════════════════
class _EntrySheet extends StatefulWidget {
  final String token, day;
  final int classId;
  final List<Map<String, dynamic>> teachers;
  final Map<String, dynamic>? entry;
  const _EntrySheet({required this.token, required this.classId, required this.teachers, required this.entry, required this.day});

  @override
  State<_EntrySheet> createState() => _EntrySheetState();
}

class _EntrySheetState extends State<_EntrySheet> {
  late String _day = widget.entry == null ? widget.day : ttStr(widget.entry!['day']);
  late TimeOfDay _start = _parse(widget.entry?['start'], const TimeOfDay(hour: 8, minute: 0));
  late TimeOfDay _end = _parse(widget.entry?['end'], const TimeOfDay(hour: 8, minute: 40));
  late final TextEditingController _subject = TextEditingController(text: ttStr(widget.entry?['subject']));
  late final TextEditingController _room = TextEditingController(text: ttStr(widget.entry?['room']));
  late final TextEditingController _notes = TextEditingController(text: ttStr(widget.entry?['notes']));
  late int _teacherId = ttInt(widget.entry?['teacher_id']);
  late bool _shared = widget.entry == null ? true : widget.entry!['shared'] == true;
  late String _color = ttStr(widget.entry?['color']).isEmpty ? ttSwatches.first : ttStr(widget.entry!['color']).toLowerCase();
  bool _busy = false;

  static TimeOfDay _parse(dynamic v, TimeOfDay fallback) {
    final p = ttStr(v).split(':');
    if (p.length < 2) return fallback;
    return TimeOfDay(hour: int.tryParse(p[0]) ?? fallback.hour, minute: int.tryParse(p[1]) ?? fallback.minute);
  }

  String _hhmm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

  @override
  void dispose() {
    _subject.dispose();
    _room.dispose();
    _notes.dispose();
    super.dispose();
  }

  Future<void> _pick(bool start) async {
    final t = await showTimePicker(context: context, initialTime: start ? _start : _end);
    if (t != null) setState(() => start ? _start = t : _end = t);
  }

  Future<void> _save() async {
    if (_subject.text.trim().isEmpty) {
      _snack('Please enter the subject.');
      return;
    }
    if (_hhmm(_start).compareTo(_hhmm(_end)) >= 0) {
      _snack('End time must be after start time.');
      return;
    }
    setState(() => _busy = true);
    final r = await TtApi.call(widget.token, 'save_entry', {
      'entry_id': '${ttInt(widget.entry?['id'])}',
      'class_id': '${widget.classId}',
      'day_of_week': _day,
      'start_time': _hhmm(_start),
      'end_time': _hhmm(_end),
      'subject_name': _subject.text.trim(),
      'teacher_id': '$_teacherId',
      'room': _room.text.trim(),
      'notes': _notes.text.trim(),
      'shared': _shared ? '1' : '0',
      'color': _color,
    });
    if (!mounted) return;
    if (r['success'] == true) {
      Navigator.pop(context, true);
    } else {
      setState(() => _busy = false);
      _snack('${r['message'] ?? 'Could not save the lesson'}');
    }
  }

  void _snack(String m) => ScaffoldMessenger.of(context)..hideCurrentSnackBar()..showSnackBar(SnackBar(content: Text(m), backgroundColor: Colors.red, behavior: SnackBarBehavior.floating));

  @override
  Widget build(BuildContext context) {
    final editing = widget.entry != null;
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
              Text(editing ? 'Edit lesson' : 'Add lesson', style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: kRText)),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                value: _day,
                decoration: const InputDecoration(labelText: 'Day', border: OutlineInputBorder()),
                items: [for (final d in ttDays) DropdownMenuItem(value: d, child: Text(d))],
                onChanged: (v) => setState(() => _day = v ?? _day),
              ),
              const SizedBox(height: 12),
              Row(children: [
                Expanded(child: _timeBox('Start', _start, () => _pick(true))),
                const SizedBox(width: 12),
                Expanded(child: _timeBox('End', _end, () => _pick(false))),
              ]),
              const SizedBox(height: 12),
              TextField(controller: _subject, textCapitalization: TextCapitalization.words, decoration: const InputDecoration(labelText: 'Subject', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                value: widget.teachers.any((t) => ttInt(t['user_id']) == _teacherId) ? _teacherId : 0,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Teacher (optional)', border: OutlineInputBorder()),
                items: [
                  const DropdownMenuItem(value: 0, child: Text('— Not set —')),
                  for (final t in widget.teachers) DropdownMenuItem(value: ttInt(t['user_id']), child: Text(ttStr(t['fullname']))),
                ],
                onChanged: (v) => setState(() => _teacherId = v ?? 0),
              ),
              const SizedBox(height: 12),
              TextField(controller: _room, decoration: const InputDecoration(labelText: 'Room (optional)', border: OutlineInputBorder())),
              const SizedBox(height: 12),
              TextField(controller: _notes, maxLines: 2, decoration: const InputDecoration(labelText: 'Notes (optional)', border: OutlineInputBorder())),
              const SizedBox(height: 14),
              const Text('Colour', style: TextStyle(fontWeight: FontWeight.w800, color: kRText)),
              const SizedBox(height: 8),
              Wrap(spacing: 10, runSpacing: 10, children: [
                for (final h in ttSwatches)
                  GestureDetector(
                    onTap: () => setState(() => _color = h),
                    child: Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(color: ttColor(h, kRPrimary), shape: BoxShape.circle, border: Border.all(color: _color == h ? kRText : Colors.transparent, width: 3)),
                      child: _color == h ? const Icon(Icons.check, color: Colors.white, size: 18) : null,
                    ),
                  ),
              ]),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                value: _shared,
                onChanged: (v) => setState(() => _shared = v),
                title: const Text('Visible to students', style: TextStyle(fontSize: 14.5, fontWeight: FontWeight.w700)),
                subtitle: const Text('Students of this class can see the lesson in their app.', style: TextStyle(fontSize: 12)),
              ),
              const SizedBox(height: 6),
              ElevatedButton.icon(
                onPressed: _busy ? null : _save,
                style: ElevatedButton.styleFrom(backgroundColor: kRPrimary, foregroundColor: Colors.white, padding: const EdgeInsets.symmetric(vertical: 14), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                icon: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.check),
                label: Text(editing ? 'Save changes' : 'Add lesson', style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  Widget _timeBox(String label, TimeOfDay t, VoidCallback onTap) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: InputDecorator(
          decoration: InputDecoration(labelText: label, border: const OutlineInputBorder(), suffixIcon: const Icon(Icons.access_time)),
          child: Text(t.format(context), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ),
      );
}
