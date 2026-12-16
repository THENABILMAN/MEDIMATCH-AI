import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import '../widgets/desk.dart';
import '../widgets/stages.dart';

/// One chamber day: the doctor's status, and the patients in the order they will be called.
class TodayScreen extends StatefulWidget {
  const TodayScreen({super.key, required this.doctor, required this.day, required this.onDay, this.picker, this.poll = true});

  final AssistedDoctor doctor;

  /// A Dhaka date, YYYY-MM-DD
  final String day;
  final void Function(String day) onDay;
  final Widget? picker;

  /// Off in tests, which cannot wait on a timer
  final bool poll;

  @override
  State<TodayScreen> createState() => _TodayScreenState();
}

class _TodayScreenState extends State<TodayScreen> {
  DayBoard? _board;
  String? _error;
  bool _busy = false;
  Timer? _timer;

  String get _doctorId => widget.doctor.doctorId;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.poll) _timer = Timer.periodic(const Duration(seconds: 15), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final board = await Api.instance.dayBoard(_doctorId, widget.day);
      if (mounted) {
        setState(() {
          _board = board;
          _error = null;
        });
      }
    } on ApiError catch (error) {
      if (mounted && _board == null) setState(() => _error = error.message);
    }
  }

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showMessage(context, done);
      await _load();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _shiftDay(int days) {
    final date = DateTime.parse('${widget.day}T12:00:00Z').add(Duration(days: days));
    widget.onDay(dhakaDay(date));
  }

  Future<void> _editStatus() async {
    final board = _board;
    if (board == null) return;
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _StatusSheet(board: board, doctorId: _doctorId),
    );
    if (saved == true) {
      if (mounted) showMessage(context, 'Saved. Waiting patients have been told.');
      await _load();
    }
  }

  Future<void> _anotherDay(QueueEntry entry) async {
    final List<SerialDay> days;
    try {
      days = (await Api.instance.chamberDays(_doctorId)).where((d) => d.visitDate != widget.day && d.serialsLeft > 0).toList();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
      return;
    }
    if (!mounted) return;
    final chosen = await showModalBottomSheet<SerialDay>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(shrinkWrap: true, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text(
              'Move ${entry.patientName} to another day. They keep their deposit and get a new serial. '
              'Serial ${entry.serialNo} is not given to anyone else.',
            ),
          ),
          if (days.isEmpty)
            const Padding(padding: EdgeInsets.all(20), child: Text('No other day in the next two weeks has a serial left.')),
          for (final day in days)
            ListTile(
              title: Text(formatDay(day.opens)),
              subtitle: Text('${day.serialsLeft} serial${day.serialsLeft == 1 ? '' : 's'} left'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.pop(context, day),
            ),
        ]),
      ),
    );
    if (chosen != null) {
      await _run(() => Api.instance.rescheduleSerial(entry.appointmentId, chosen.visitDate), 'Moved. The patient has been told.');
    }
  }

  Future<void> _cancel(QueueEntry entry) async {
    final ok = await confirm(
      context,
      title: 'Cancel this serial?',
      body: 'Cancel serial ${entry.serialNo} for ${entry.patientName}? A paid deposit is returned in full and the patient is told.',
      action: 'Cancel serial',
      danger: true,
    );
    if (ok) await _run(() => Api.instance.chamberAction(entry.appointmentId, 'cancel'), 'Serial cancelled');
  }

  @override
  Widget build(BuildContext context) {
    final today = widget.day == dhakaDay(DateTime.now());
    final label = formatDay(DateTime.parse('${widget.day}T12:00:00+06:00'));
    return Scaffold(
      appBar: AppBar(
        title: Text(today ? 'Today' : label),
        actions: [
          IconButton(tooltip: 'Previous day', onPressed: () => _shiftDay(-1), icon: const Icon(Icons.chevron_left)),
          IconButton(tooltip: 'Next day', onPressed: () => _shiftDay(1), icon: const Icon(Icons.chevron_right)),
          ?widget.picker,
        ],
      ),
      body: _error != null
          ? ErrorView(message: _error!, onRetry: _load)
          : _board == null
              ? const Center(child: CircularProgressIndicator())
              : RefreshIndicator(onRefresh: _load, child: _body(_board!, label)),
    );
  }

  static Widget? _serving(DayBoard board) {
    final booked = board.entries.where((e) => e.status == 'booked' && e.serialNo != null).toList();
    final now = booked.where((e) => e.serialNo == board.nowServing).firstOrNull;
    if (now == null) return null;
    final rest = booked.where((e) => e != now).toList();
    final next = rest.firstOrNull;
    return ServingStage(
      serial: now.serialNo!,
      patient: now.patientName,
      next: next == null ? null : (serial: next.serialNo!, patient: next.patientName),
      after: rest.length,
    );
  }

  Widget _body(DayBoard board, String label) {
    if (!board.sits) {
      return ListView(children: const [
        SizedBox(height: 120),
        EmptyView(art: Sewn(Picture.calendar), title: 'No chamber on this day', body: 'The doctor does not sit on this weekday.'),
      ]);
    }
    if (board.closed) {
      return ListView(children: const [
        SizedBox(height: 120),
        EmptyView(art: Sewn(Picture.calendar), title: 'This day is closed', body: 'Its serials were cancelled and the deposits returned.'),
      ]);
    }
    final waiting = board.entries.where((e) => e.waiting).toList();
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
      Text('${widget.doctor.fullName} · $label', style: const TextStyle(color: Palette.muted)),
      const SizedBox(height: 8),
      ?_serving(board),
      Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text('Doctor’s status', style: Headings.small)),
              Tag(chamberStatusNames[board.status] ?? board.status,
                  color: board.status == 'in_chamber' ? Palette.success : Palette.muted,
                  background: board.status == 'in_chamber' ? Palette.successTint : Palette.primaryTint),
            ]),
            const SizedBox(height: 6),
            Text(
              [
                if (board.opens != null) 'Opens ${formatTime(board.opens!)}',
                if (board.nowServing != null) 'Now serving serial ${board.nowServing}',
                if (board.backAt != null && (board.status == 'on_break' || board.status == 'away'))
                  'Back about ${formatTime(board.backAt!)}',
                if (board.delayMinutes > 0) '${board.delayMinutes} min late',
                if (board.note != null && board.note!.isNotEmpty) board.note!,
              ].join(' · '),
              style: const TextStyle(color: Palette.muted),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(onPressed: _editStatus, icon: const Icon(Icons.campaign_outlined), label: const Text('Update status')),
          ]),
        ),
      ),
      SectionTitle('Call order · ${waiting.length} waiting'),
      if (board.entries.isEmpty)
        const Padding(
          padding: EdgeInsets.symmetric(vertical: 24),
          child: Text('No serials on this day yet.', textAlign: TextAlign.center, style: TextStyle(color: Palette.muted)),
        ),
      for (final entry in board.entries)
        _QueueCard(
          entry: entry,
          serving: entry.status == 'booked' && entry.serialNo == board.nowServing,
          first: waiting.indexOf(entry) == 0,
          last: waiting.indexOf(entry) == waiting.length - 1,
          busy: _busy,
          onMove: (direction) => _run(() => Api.instance.moveSerial(entry.appointmentId, direction), 'Call order changed'),
          onSeen: () => _run(() => Api.instance.chamberAction(entry.appointmentId, 'complete'), 'Marked as seen'),
          onNoShow: () => _run(() => Api.instance.chamberAction(entry.appointmentId, 'no-show'), 'Marked as not coming'),
          onAnotherDay: () => _anotherDay(entry),
          onCancel: () => _cancel(entry),
        ),
    ]);
  }
}

class _QueueCard extends StatelessWidget {
  const _QueueCard({
    required this.entry,
    required this.serving,
    required this.first,
    required this.last,
    required this.busy,
    required this.onMove,
    required this.onSeen,
    required this.onNoShow,
    required this.onAnotherDay,
    required this.onCancel,
  });

  final QueueEntry entry;
  final bool serving;
  final bool first;
  final bool last;
  final bool busy;
  final void Function(String direction) onMove;
  final VoidCallback onSeen;
  final VoidCallback onNoShow;
  final VoidCallback onAnotherDay;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Card(
          color: serving ? Palette.primaryTint : null,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Text('Serial ${entry.serialNo}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(entry.patientName, style: const TextStyle(fontWeight: FontWeight.w700), overflow: TextOverflow.ellipsis),
                ),
                Tag.appointment(entry.status),
              ]),
              Text(
                [
                  entry.patientPhone ?? 'No phone number',
                  if (serving) 'With the doctor' else if (entry.waiting && entry.ahead != null) '${entry.ahead} ahead',
                  if (entry.waiting && entry.turn != null) 'turn about ${formatTime(entry.turn!)}',
                  if (entry.status == 'pending_payment' && !entry.depositChecked) 'deposit not paid',
                ].join(' · '),
                style: const TextStyle(color: Palette.muted),
              ),
              if (entry.waiting) ...[
                const SizedBox(height: 8),
                Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  IconButton(tooltip: 'Move ${entry.patientName} up', onPressed: busy || first ? null : () => onMove('up'), icon: const Icon(Icons.arrow_upward)),
                  IconButton(tooltip: 'Move ${entry.patientName} down', onPressed: busy || last ? null : () => onMove('down'), icon: const Icon(Icons.arrow_downward)),
                  IconButton(tooltip: 'Move ${entry.patientName} to the end', onPressed: busy || last ? null : () => onMove('end'), icon: const Icon(Icons.vertical_align_bottom)),
                  if (entry.status == 'booked') ...[
                    (serving ? FilledButton.new : OutlinedButton.new)(onPressed: busy ? null : onSeen, child: const Text('Seen')),
                    OutlinedButton(onPressed: busy ? null : onNoShow, child: const Text('Didn’t come')),
                  ],
                  OutlinedButton(onPressed: busy ? null : onAnotherDay, child: const Text('Another day')),
                  TextButton(onPressed: busy ? null : onCancel, child: const Text('Cancel')),
                ]),
              ],
            ]),
          ),
        ),
      );
}

/// Sets the doctor's status, when they are back, how late they are, and a note. Patients are told.
class _StatusSheet extends StatefulWidget {
  const _StatusSheet({required this.board, required this.doctorId});

  final DayBoard board;
  final String doctorId;

  @override
  State<_StatusSheet> createState() => _StatusSheetState();
}

class _StatusSheetState extends State<_StatusSheet> {
  late String _status = widget.board.status;
  late TimeOfDay? _back = widget.board.backAt == null ? null : TimeOfDay.fromDateTime(widget.board.backAt!);
  late final _delay = TextEditingController(text: '${widget.board.delayMinutes}');
  late final _note = TextEditingController(text: widget.board.note ?? '');
  bool _saving = false;

  bool get _needsBack => _status == 'on_break' || _status == 'away';

  @override
  void dispose() {
    _delay.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickBack() async {
    final picked = await showTimePicker(context: context, initialTime: _back ?? TimeOfDay.now());
    if (picked != null) setState(() => _back = picked);
  }

  Future<void> _save() async {
    if (_needsBack && _back == null) {
      showMessage(context, 'Say when the doctor will be back.');
      return;
    }
    setState(() => _saving = true);
    try {
      final back = _back;
      await Api.instance.setChamberStatus(
        widget.doctorId,
        widget.board.day,
        status: _status,
        // The chamber's clock is Dhaka time, which has no daylight saving
        backAt: _needsBack && back != null
            ? DateTime.parse('${widget.board.day}T${back.hour.toString().padLeft(2, '0')}:${back.minute.toString().padLeft(2, '0')}:00+06:00')
            : null,
        delayMinutes: (int.tryParse(_delay.text.trim()) ?? 0).clamp(0, 600),
        note: _note.text,
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('Doctor’s status', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
          const SizedBox(height: 12),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final entry in chamberStatusNames.entries)
              ChoiceChip(label: Text(entry.value), selected: _status == entry.key, onSelected: (_) => setState(() => _status = entry.key)),
          ]),
          if (_needsBack) ...[
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _pickBack,
              icon: const Icon(Icons.schedule),
              label: Text(_back == null ? 'Back at…' : 'Back at ${_back!.format(context)}'),
            ),
          ],
          const SizedBox(height: 12),
          TextField(
            controller: _delay,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(labelText: 'Running late, minutes'),
          ),
          const SizedBox(height: 12),
          TextField(controller: _note, maxLength: 200, decoration: const InputDecoration(labelText: 'Note for patients (optional)')),
          const SizedBox(height: 8),
          SizedBox(
            width: double.infinity,
            child: FilledButton(onPressed: _saving ? null : _save, child: const Text('Save and tell patients')),
          ),
        ]),
      );
}
