import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';

/// The days the doctor sits in the next two weeks, to open or close.
class DaysScreen extends StatelessWidget {
  const DaysScreen({super.key, required this.doctor, required this.onOpen, this.picker});

  final AssistedDoctor doctor;
  final void Function(String day) onOpen;
  final Widget? picker;

  Future<void> _close(BuildContext context, SerialDay day, Future<void> Function() reload) async {
    final taken = day.maxSerials - day.serialsLeft;
    final ok = await confirm(
      context,
      title: 'Close this day?',
      body: '$taken serial${taken == 1 ? ' is' : 's are'} cancelled on ${formatDay(day.opens)}, '
          'deposits are returned in full, and the patients are told.',
      action: 'Close day',
      danger: true,
    );
    if (!ok) return;
    try {
      await Api.instance.closeChamberDay(doctor.doctorId, day.visitDate);
      if (context.mounted) showMessage(context, 'Day closed. Patients have been told.');
      await reload();
    } on ApiError catch (error) {
      if (context.mounted) showMessage(context, error.message);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Coming days'), actions: [?picker]),
        body: Loader<List<SerialDay>>(
          load: () => Api.instance.chamberDays(doctor.doctorId),
          builder: (context, days, reload) => RefreshIndicator(
            onRefresh: reload,
            child: days.isEmpty
                ? ListView(children: const [
                    SizedBox(height: 120),
                    EmptyView(art: Sewn(Picture.calendar), title: 'No chamber days ahead', body: 'The doctor has not set the days they sit.'),
                  ])
                : ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
                    for (final day in days)
                      Card(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(formatDay(day.opens), style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            Text(
                              'Opens ${formatTime(day.opens)} · ${day.maxSerials - day.serialsLeft} of ${day.maxSerials} serials taken',
                              style: const TextStyle(color: Palette.muted),
                            ),
                            const SizedBox(height: 8),
                            Wrap(spacing: 8, children: [
                              OutlinedButton(onPressed: () => onOpen(day.visitDate), child: const Text('Open day')),
                              TextButton(onPressed: () => _close(context, day, reload), child: const Text('Close day')),
                            ]),
                          ]),
                        ),
                      ),
                  ]),
          ),
        ),
      );
}
