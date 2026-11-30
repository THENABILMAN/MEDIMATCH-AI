import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// The times a doctor is open for booking.
class AvailabilityScreen extends StatefulWidget {
  const AvailabilityScreen({super.key});

  @override
  State<AvailabilityScreen> createState() => _AvailabilityScreenState();
}

class _AvailabilityScreenState extends State<AvailabilityScreen> {
  Key _version = UniqueKey();

  void _reload() => setState(() => _version = UniqueKey());

  Future<void> _add() async {
    final added = await showModalBottomSheet<bool>(context: context, isScrollControlled: true, builder: (_) => const _AddSlot());
    if (added == true) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Availability')),
        floatingActionButton: FloatingActionButton.extended(onPressed: _add, icon: const Icon(Icons.add), label: const Text('Add a time')),
        body: Loader<List<Slot>>(
          key: _version,
          load: Api.instance.mySlots,
          builder: (context, slots, reload) {
            final upcoming = slots.where((slot) => slot.end.isAfter(DateTime.now())).toList()
              ..sort((a, b) => a.start.compareTo(b.start));
            if (upcoming.isEmpty) {
              return const EmptyView(
                icon: Icons.schedule,
                title: 'No open times',
                body: 'Add times when patients can book you. Your profile must be approved first.',
              );
            }
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 96),
                itemCount: upcoming.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) => _SlotTile(slot: upcoming[index], onChanged: reload),
              ),
            );
          },
        ),
      );
}

class _SlotTile extends StatelessWidget {
  const _SlotTile({required this.slot, required this.onChanged});

  final Slot slot;
  final Future<void> Function() onChanged;

  Future<void> _delete(BuildContext context) async {
    final ok = await confirm(context, title: 'Remove this time?', body: formatDateTime(slot.start), action: 'Remove', danger: true);
    if (!ok) return;
    try {
      await Api.instance.deleteSlot(slot.id);
      await onChanged();
    } on ApiError catch (error) {
      if (context.mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: const Icon(Icons.event_available_outlined),
          title: Text(formatDay(slot.start), style: const TextStyle(fontWeight: FontWeight.w700)),
          subtitle: Text('${formatTime(slot.start)} to ${formatTime(slot.end)}'),
          trailing: slot.isBooked
              ? const Tag('Booked', color: Palette.success, background: Palette.successTint)
              : IconButton(tooltip: 'Remove', icon: const Icon(Icons.delete_outline), onPressed: () => _delete(context)),
        ),
      );
}

class _AddSlot extends StatefulWidget {
  const _AddSlot();

  @override
  State<_AddSlot> createState() => _AddSlotState();
}

class _AddSlotState extends State<_AddSlot> {
  DateTime _day = DateTime.now().add(const Duration(days: 1));
  TimeOfDay _time = const TimeOfDay(hour: 17, minute: 0);
  int _minutes = 30;
  bool _busy = false;

  DateTime get _start => DateTime(_day.year, _day.month, _day.day, _time.hour, _time.minute);

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await Api.instance.addSlot(_start, _start.add(Duration(minutes: _minutes)));
      if (mounted) Navigator.pop(context, true);
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Add an open time', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            icon: const Icon(Icons.calendar_today_outlined),
            label: Text(formatDay(_day)),
            onPressed: () async {
              final now = DateTime.now();
              final day = await showDatePicker(context: context, initialDate: _day, firstDate: now, lastDate: now.add(const Duration(days: 90)));
              if (day != null) setState(() => _day = day);
            },
          ),
          const SizedBox(height: 12),
          OutlinedButton.icon(
            icon: const Icon(Icons.access_time),
            label: Text(_time.format(context)),
            onPressed: () async {
              final time = await showTimePicker(context: context, initialTime: _time);
              if (time != null) setState(() => _time = time);
            },
          ),
          const SizedBox(height: 16),
          SegmentedButton<int>(
            segments: const [
              ButtonSegment(value: 15, label: Text('15 min')),
              ButtonSegment(value: 30, label: Text('30 min')),
              ButtonSegment(value: 60, label: Text('1 hour')),
            ],
            selected: {_minutes},
            onSelectionChanged: (choice) => setState(() => _minutes = choice.first),
          ),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Add time')),
        ]),
      );
}
