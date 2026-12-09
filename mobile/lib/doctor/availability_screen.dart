import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Weekdays in the order a Bangladeshi week runs, Saturday first. 0 is Sunday.
const _weekOrder = [6, 0, 1, 2, 3, 4, 5];
const _weekdayNames = ['Sunday', 'Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday'];

String _dateText(DateTime day) =>
    '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

/// The days a doctor sits and gives serials, and the dates they will not sit.
class AvailabilityScreen extends StatefulWidget {
  const AvailabilityScreen({super.key});

  @override
  State<AvailabilityScreen> createState() => _AvailabilityScreenState();
}

class _Row {
  _Row(this.weekday, ChamberDay? day)
      : sits = day != null,
        opens = day?.opens ?? const ClockTime(16, 0),
        maxSerials = TextEditingController(text: '${day?.maxSerials ?? 30}'),
        minutes = TextEditingController(text: '${day?.minutesPerPatient ?? 10}');

  final int weekday;
  bool sits;
  ClockTime opens;
  final TextEditingController maxSerials;
  final TextEditingController minutes;
}

class _AvailabilityScreenState extends State<AvailabilityScreen> {
  late Future<void> _loading = _load();
  List<_Row> _rows = [];
  List<Closure> _closures = [];
  bool _busy = false;

  Future<void> _load() async {
    final results = await Future.wait([Api.instance.mySchedule(), Api.instance.myClosures()]);
    final days = results[0] as List<ChamberDay>;
    _closures = results[1] as List<Closure>;
    _rows = [
      for (final weekday in _weekOrder) _Row(weekday, days.where((d) => d.weekday == weekday).firstOrNull),
    ];
  }

  Future<void> _reload() async {
    final next = _load();
    setState(() => _loading = next);
    await next.then((_) {}, onError: (_) {});
  }

  Future<void> _save() async {
    final sitting = _rows.where((row) => row.sits).toList();
    for (final row in sitting) {
      final serials = int.tryParse(row.maxSerials.text) ?? 0;
      final minutes = int.tryParse(row.minutes.text) ?? 0;
      if (serials < 1 || serials > 200 || minutes < 2 || minutes > 120) {
        showMessage(context, '${_weekdayNames[row.weekday]} needs 1 to 200 serials and at least 2 minutes a patient.');
        return;
      }
    }
    setState(() => _busy = true);
    try {
      await Api.instance.saveSchedule([
        for (final row in sitting)
          ChamberDay(
            weekday: row.weekday,
            opens: row.opens,
            maxSerials: int.parse(row.maxSerials.text),
            minutesPerPatient: int.parse(row.minutes.text),
          ),
      ]);
      if (mounted) showMessage(context, 'Weekly plan saved');
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _closeDate() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: now.add(const Duration(days: 1)),
      firstDate: now,
      lastDate: now.add(const Duration(days: 60)),
      helpText: 'Close a date',
    );
    if (day == null || !mounted) return;
    final ok = await confirm(
      context,
      title: 'Close ${formatDay(day)}?',
      body: 'Nobody can take a serial that day. Patients who already have one are cancelled and refunded in full.',
      action: 'Close this date',
      danger: true,
    );
    if (!ok) return;
    try {
      await Api.instance.closeDate(_dateText(day));
      await _reload();
      if (mounted) showMessage(context, '${formatDay(day)} is closed');
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  Future<void> _reopen(Closure closure) async {
    try {
      await Api.instance.reopenDate(closure.closedOn);
      await _reload();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  Future<void> _pickTime(_Row row) async {
    final time = await showTimePicker(context: context, initialTime: TimeOfDay(hour: row.opens.hour, minute: row.opens.minute));
    if (time != null) setState(() => row.opens = ClockTime(time.hour, time.minute));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Chamber days')),
        body: FutureBuilder<void>(
          future: _loading,
          builder: (context, snapshot) {
            if (snapshot.hasError) return ErrorView(message: snapshot.error.toString(), onRetry: _reload);
            if (snapshot.connectionState != ConnectionState.done) return const Center(child: CircularProgressIndicator());
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
                const Text(
                  'Tick the days you sit. Patients take serials, 1, 2, 3, in the order they book.',
                  style: TextStyle(color: Palette.muted),
                ),
                const SectionTitle('Weekly plan'),
                for (final row in _rows)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 4, 12, 4),
                        child: Column(children: [
                          CheckboxListTile(
                            key: Key('sits-${row.weekday}'),
                            contentPadding: const EdgeInsets.symmetric(horizontal: 8),
                            controlAffinity: ListTileControlAffinity.leading,
                            title: Text(_weekdayNames[row.weekday], style: const TextStyle(fontWeight: FontWeight.w700)),
                            subtitle: row.sits ? null : const Text('Not sitting'),
                            value: row.sits,
                            onChanged: (value) => setState(() => row.sits = value ?? false),
                          ),
                          if (row.sits)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(12, 0, 0, 8),
                              child: Row(children: [
                                Expanded(
                                  child: OutlinedButton.icon(
                                    onPressed: () => _pickTime(row),
                                    icon: const Icon(Icons.schedule, size: 18),
                                    label: Text(row.opens.label),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 84,
                                  child: TextField(
                                    key: Key('serials-${row.weekday}'),
                                    controller: row.maxSerials,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(labelText: 'Serials'),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 84,
                                  child: TextField(
                                    controller: row.minutes,
                                    keyboardType: TextInputType.number,
                                    decoration: const InputDecoration(labelText: 'Minutes'),
                                  ),
                                ),
                              ]),
                            ),
                        ]),
                      ),
                    ),
                  ),
                const SizedBox(height: 4),
                FilledButton(onPressed: _busy ? null : _save, child: const Text('Save weekly plan')),
                const SizedBox(height: 4),
                const Text('Serials already taken keep their numbers and times.', style: TextStyle(color: Palette.muted)),
                const SectionTitle('Days you will not sit'),
                const Text(
                  'Close a date for a holiday or leave. Everyone with a serial that day is cancelled and refunded.',
                  style: TextStyle(color: Palette.muted),
                ),
                const SizedBox(height: 8),
                for (final closure in _closures)
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.event_busy),
                      title: Text(formatDay(DateTime.parse(closure.closedOn))),
                      subtitle: closure.reason == null ? null : Text(closure.reason!),
                      trailing: IconButton(
                        tooltip: 'Open this date again',
                        icon: const Icon(Icons.delete_outline),
                        onPressed: () => _reopen(closure),
                      ),
                    ),
                  ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _closeDate,
                  icon: const Icon(Icons.event_busy_outlined),
                  label: const Text('Close a date'),
                ),
                const SizedBox(height: 8),
                const Text('All times are in Dhaka time.', style: TextStyle(color: Palette.muted)),
              ]),
            );
          },
        ),
      );
}
