import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/record_view.dart';

const _commonTests = ['CBC', 'RBS', 'FBS', 'HbA1c', 'Lipid profile', 'S. creatinine', 'Urine R/E', 'Chest X-ray', 'ECG'];

/// Writes a new record, edits a draft, or shows a sent one with a way to correct it.
class RecordEditorScreen extends StatefulWidget {
  const RecordEditorScreen({super.key, required this.patient, this.recordId, this.appointmentId});

  final PatientDetail patient;
  final String? recordId;
  final String? appointmentId;

  @override
  State<RecordEditorScreen> createState() => _RecordEditorScreenState();
}

class _MedicineRow {
  _MedicineRow([Medicine? m])
      : name = TextEditingController(text: m?.name),
        dose = TextEditingController(text: m?.dose),
        frequency = TextEditingController(text: m?.frequency),
        duration = TextEditingController(text: m?.duration),
        instructions = TextEditingController(text: m?.instructions);

  final TextEditingController name, dose, frequency, duration, instructions;

  bool get isBlank => [name, dose, frequency, duration, instructions].every((c) => c.text.trim().isEmpty);

  Medicine get value => Medicine(
        name: name.text.trim(),
        dose: dose.text.trim(),
        frequency: frequency.text.trim(),
        duration: duration.text.trim(),
        instructions: instructions.text.trim(),
      );
}

class _RecordEditorScreenState extends State<RecordEditorScreen> {
  MedicalRecord? _record;
  bool _loading = false;
  bool _busy = false;
  String? _error;

  final _diagnosis = TextEditingController();
  final _advice = TextEditingController();
  final _note = TextEditingController();
  final List<_MedicineRow> _medicines = [];
  final List<LabTest> _tests = [];
  DateTime? _followUp;
  String? _visit;

  @override
  void initState() {
    super.initState();
    _visit = widget.appointmentId;
    if (widget.recordId != null) {
      _load(widget.recordId!);
    } else {
      _medicines.add(_MedicineRow());
    }
  }

  Future<void> _load(String id) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      _fill(await Api.instance.record(id));
    } on ApiError catch (error) {
      _error = error.message;
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _fill(MedicalRecord r) {
    _record = r;
    _diagnosis.text = r.diagnosis ?? '';
    _advice.text = r.advice ?? '';
    _note.text = r.privateNote ?? '';
    _medicines
      ..clear()
      ..addAll(r.medicines.map(_MedicineRow.new));
    if (_medicines.isEmpty) _medicines.add(_MedicineRow());
    _tests
      ..clear()
      ..addAll(r.tests);
    _followUp = r.followUpDate;
    _visit = r.appointmentId;
  }

  /// Saves the draft. Returns null and explains why if a row is missing its name.
  Future<MedicalRecord?> _save() async {
    final rows = _medicines.where((row) => !row.isBlank).toList();
    if (rows.any((row) => row.name.text.trim().isEmpty)) {
      showMessage(context, 'Give every medicine a name, or clear the empty row.');
      return null;
    }
    final saved = await Api.instance.saveRecord(
      id: _record?.id,
      patientId: widget.patient.patient.id,
      appointmentId: _visit,
      diagnosis: _diagnosis.text.trim(),
      medicines: rows.map((row) => row.value).toList(),
      tests: _tests,
      advice: _advice.text.trim(),
      followUp: _followUp,
      privateNote: _note.text.trim(),
    );
    _record = saved;
    return saved;
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() => _busy = true);
    try {
      await action();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _saveDraft() => _run(() async {
        if (await _save() != null && mounted) showMessage(context, 'Draft saved');
      });

  Future<void> _send() async {
    final ok = await confirm(
      context,
      title: 'Send this to ${widget.patient.patient.fullName}?',
      body: 'Once sent, it can’t be changed. If you find a mistake later, you can send a correction.',
      action: 'Send',
    );
    if (!ok) return;
    await _run(() async {
      final saved = await _save();
      if (saved == null) return;
      await Api.instance.sendRecord(saved.id);
      if (!mounted) return;
      showMessage(context, 'Sent to ${widget.patient.patient.fullName}');
      Navigator.pop(context, true);
    });
  }

  Future<void> _delete() async {
    final ok = await confirm(
      context,
      title: 'Delete this draft?',
      body: 'The patient never saw it.',
      action: 'Delete draft',
      danger: true,
    );
    if (!ok) return;
    await _run(() async {
      await Api.instance.deleteRecord(_record!.id);
      if (mounted) Navigator.pop(context, true);
    });
  }

  Future<void> _correct() => _run(() async {
        final draft = await Api.instance.correctRecord(_record!.id);
        setState(() => _fill(draft));
      });

  Future<void> _addTest() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Add a test'),
        content: TextField(controller: controller, autofocus: true, maxLength: 120),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text.trim()), child: const Text('Add')),
        ],
      ),
    );
    if (name != null && name.isNotEmpty) setState(() => _tests.add(LabTest(name: name)));
  }

  @override
  Widget build(BuildContext context) {
    final record = _record;
    final title = record == null ? 'New record' : (record.isDraft ? 'Draft record' : 'Sent record');
    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_error != null) {
      body = ErrorView(message: _error!, onRetry: () => _load(widget.recordId!));
    } else if (record != null && !record.isDraft) {
      body = _sentView(record);
    } else {
      body = _form();
    }
    return Scaffold(appBar: AppBar(title: Text(title)), body: body);
  }

  Widget _sentView(MedicalRecord r) => ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
        RecordView(record: r, onOpenRecord: (id) => _load(id)),
        const SizedBox(height: 12),
        Text(r.readAt != null ? 'The patient has opened this record.' : 'The patient hasn’t opened this record yet.',
            style: const TextStyle(color: Palette.muted)),
        if (r.replacedById == null) ...[
          const SizedBox(height: 12),
          OutlinedButton(onPressed: _busy ? null : _correct, child: const Text('Send a correction')),
        ],
        const SectionTitle('Test reports'),
        if (r.reports.isEmpty)
          const Text('The patient hasn’t sent any reports for this record yet.', style: TextStyle(color: Palette.muted)),
        for (final report in r.reports)
          Padding(padding: const EdgeInsets.only(bottom: 8), child: ReportTile(report: report, showNew: true)),
      ]);

  Widget _form() {
    final visits = widget.patient.visits;
    InputDecoration label(String text, [String? hint]) => InputDecoration(labelText: text, hintText: hint);
    return ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
      Text('For ${widget.patient.patient.fullName}', style: const TextStyle(color: Palette.muted)),
      if (_record?.replacesId != null)
        const Padding(
          padding: EdgeInsets.only(top: 8),
          child: Text('You are correcting a record you sent. The patient will see this replaces it.',
              style: TextStyle(color: Palette.warning, fontWeight: FontWeight.w600)),
        ),
      const SizedBox(height: 12),
      DropdownButtonFormField<String?>(
        initialValue: visits.any((v) => v.appointmentId == _visit) ? _visit : null,
        isExpanded: true,
        decoration: label('Visit'),
        items: [
          const DropdownMenuItem(value: null, child: Text('Not tied to a visit')),
          for (final v in visits)
            DropdownMenuItem(
              value: v.appointmentId,
              child: Text(v.start == null ? 'Time unavailable' : formatDateTime(v.start!)),
            ),
        ],
        onChanged: _record?.replacesId != null ? null : (value) => setState(() => _visit = value),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _diagnosis,
        maxLines: 3,
        minLines: 2,
        maxLength: 2000,
        decoration: label('What you found', 'In words the patient will understand'),
      ),
      const SectionTitle('Medicines'),
      const Text('Write how often as morning, noon and night, for example 1+0+1.', style: TextStyle(color: Palette.muted)),
      const SizedBox(height: 8),
      for (final (index, row) in _medicines.indexed)
        Padding(
          key: ObjectKey(row),
          padding: const EdgeInsets.only(bottom: 8),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(children: [
                Row(children: [
                  Expanded(
                    child: TextField(
                      key: Key('medicine-name-$index'),
                      controller: row.name,
                      decoration: label('Medicine', 'Napa 500 mg'),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Remove medicine',
                    icon: const Icon(Icons.delete_outline, color: Palette.danger),
                    onPressed: () => setState(() => _medicines.remove(row)),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: row.dose, decoration: label('Dose', '1 tablet'))),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      key: Key('medicine-frequency-$index'),
                      controller: row.frequency,
                      decoration: label('How often', '1+0+1'),
                    ),
                  ),
                ]),
                const SizedBox(height: 8),
                Row(children: [
                  Expanded(child: TextField(controller: row.duration, decoration: label('For how long', '7 days'))),
                  const SizedBox(width: 8),
                  Expanded(child: TextField(controller: row.instructions, decoration: label('Instructions', 'After meals'))),
                ]),
              ]),
            ),
          ),
        ),
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          onPressed: () => setState(() => _medicines.add(_MedicineRow())),
          icon: const Icon(Icons.add),
          label: const Text('Add medicine'),
        ),
      ),
      const SectionTitle('Tests to do'),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final test in _tests)
          InputChip(label: Text(test.name), onDeleted: () => setState(() => _tests.remove(test))),
      ]),
      const SizedBox(height: 8),
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final name in _commonTests.where((n) => !_tests.any((t) => t.name == n)))
          ActionChip(
            avatar: const Icon(Icons.add, size: 16),
            label: Text(name),
            onPressed: () => setState(() => _tests.add(LabTest(name: name))),
          ),
        ActionChip(avatar: const Icon(Icons.add, size: 16), label: const Text('Other test'), onPressed: _addTest),
      ]),
      const SectionTitle('Advice'),
      TextField(
        controller: _advice,
        maxLines: 4,
        minLines: 2,
        maxLength: 4000,
        decoration: label('Advice', 'Diet, rest, warning signs'),
      ),
      const SizedBox(height: 4),
      OutlinedButton.icon(
        onPressed: () async {
          final now = DateTime.now();
          final picked = await showDatePicker(
            context: context,
            firstDate: now,
            lastDate: now.add(const Duration(days: 365)),
            initialDate: _followUp ?? now.add(const Duration(days: 14)),
          );
          if (picked != null) setState(() => _followUp = picked);
        },
        icon: const Icon(Icons.event),
        label: Text(_followUp == null ? 'Come back on (optional)' : 'Come back on ${formatDay(_followUp!)}'),
      ),
      const SizedBox(height: 12),
      TextField(
        controller: _note,
        maxLines: 2,
        maxLength: 4000,
        decoration: label('Private note', 'Only you see this'),
      ),
      const SizedBox(height: 8),
      if (_busy)
        const Center(child: CircularProgressIndicator())
      else ...[
        FilledButton.icon(onPressed: _send, icon: const Icon(Icons.send), label: const Text('Send to patient')),
        const SizedBox(height: 8),
        OutlinedButton(onPressed: _saveDraft, child: const Text('Save draft')),
        if (_record != null) TextButton(onPressed: _delete, child: const Text('Delete draft')),
      ],
    ]);
  }
}
