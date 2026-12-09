import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'pay_deposit_screen.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// One doctor, with the coming days to take a serial. Pops with true after a booking.
class DoctorDetailScreen extends StatelessWidget {
  const DoctorDetailScreen({super.key, required this.doctorId});

  final String doctorId;

  Future<(Doctor, List<SerialDay>)> _load() async {
    final doctor = await Api.instance.doctor(doctorId);
    final days = doctor.isDirectory ? <SerialDay>[] : await Api.instance.doctorDays(doctorId);
    return (doctor, days);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Doctor')),
        body: Loader<(Doctor, List<SerialDay>)>(
          load: _load,
          builder: (context, data, reload) => _Details(doctor: data.$1, days: data.$2, reload: reload),
        ),
      );
}

class _Details extends StatefulWidget {
  const _Details({required this.doctor, required this.days, required this.reload});

  final Doctor doctor;
  final List<SerialDay> days;
  final Future<void> Function() reload;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  SerialDay? _chosen;
  bool _booking = false;

  Future<void> _book() async {
    final day = _chosen!;
    final ok = await confirm(
      context,
      title: 'Take this serial?',
      body: '${widget.doctor.fullName}\n${formatDay(day.opens)}. The chamber opens at ${formatTime(day.opens)}.',
      action: 'Get serial',
    );
    if (!ok || !mounted) return;
    setState(() => _booking = true);
    try {
      final appointment = await Api.instance.book(widget.doctor.id, day.visitDate);
      if (!mounted) return;
      showMessage(context, 'Serial ${appointment.serialNo ?? day.nextSerial} is held. Pay the deposit to confirm it.');
      await Navigator.push<bool>(
        context,
        MaterialPageRoute(builder: (_) => PayDepositScreen(appointment: appointment)),
      );
      if (mounted) Navigator.pop(context, true);
    } on ApiError catch (error) {
      if (!mounted) return;
      showMessage(context, error.message);
      setState(() => _chosen = null);
      await widget.reload();
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final doctor = widget.doctor;
    final text = Theme.of(context).textTheme;
    final place = [doctor.clinicName, doctor.city].whereType<String>().where((p) => p.isNotEmpty).join(', ');
    return Column(children: [
      Expanded(
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(18),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(doctor.fullName, style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
                if (doctor.designation != null) Text(doctor.designation!, style: const TextStyle(color: Palette.muted)),
                const SizedBox(height: 8),
                Text(doctor.specialtyNames, style: const TextStyle(fontWeight: FontWeight.w600)),
                if (place.isNotEmpty) ...[const SizedBox(height: 4), Text(place, style: const TextStyle(color: Palette.muted))],
                const SizedBox(height: 12),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  doctor.isDirectory ? Tag.notVerified : Tag.verification(doctor.verificationStatus),
                  if (doctor.yearsExperience != null) Tag('${doctor.yearsExperience} years experience'),
                  Tag(formatFee(doctor.consultationFee)),
                ]),
              ]),
            ),
          ),
          if (doctor.qualifications.isNotEmpty) ...[
            const SectionTitle('Qualifications'),
            Text(doctor.qualifications.join(', ')),
          ],
          if ((doctor.bio ?? '').isNotEmpty) ...[
            const SectionTitle('About'),
            Text(doctor.bio!, style: const TextStyle(height: 1.4)),
          ],
          if (doctor.isDirectory)
            _DirectoryNote(doctor: doctor)
          else
            _DayPicker(days: widget.days, chosen: _chosen, onChoose: (day) => setState(() => _chosen = day)),
        ]),
      ),
      if (!doctor.isDirectory)
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: _chosen == null || _booking ? null : _book,
                child: Text(_chosen == null ? 'Choose a day' : 'Get serial ${_chosen!.nextSerial}'),
              ),
            ),
          ),
        ),
    ]);
  }
}

class _DirectoryNote extends StatelessWidget {
  const _DirectoryNote({required this.doctor});

  final Doctor doctor;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16),
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Palette.warningTint, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Contact the hospital to book', style: TextStyle(fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text(
              'This doctor is listed from a public directory. MediMatch has not verified them yet, '
              'and they cannot be booked in the app.',
            ),
            if (doctor.sourceUrl != null) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: () => launchUrl(Uri.parse(doctor.sourceUrl!), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new),
                label: const Text('See the listing'),
              ),
            ],
          ]),
        ),
      );
}

class _DayPicker extends StatelessWidget {
  const _DayPicker({required this.days, required this.chosen, required this.onChoose});

  final List<SerialDay> days;
  final SerialDay? chosen;
  final ValueChanged<SerialDay> onChoose;

  @override
  Widget build(BuildContext context) {
    if (days.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 24),
        child: EmptyView(
          icon: Icons.event_busy,
          title: 'No serials to take right now',
          body: 'This doctor has no chamber days with serials left in the next two weeks.',
        ),
      );
    }
    final day = chosen;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionTitle('Choose a day'),
      SizedBox(
        height: 84,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: days.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) {
            final item = days[index];
            final selected = item.visitDate == day?.visitDate;
            final colour = selected ? Colors.white : Palette.ink;
            return Semantics(
              button: true,
              selected: selected,
              label: '${formatDay(item.opens)}, ${item.isFull ? 'full' : '${item.serialsLeft} serials left'}',
              child: InkWell(
                key: Key('day-${item.visitDate}'),
                borderRadius: BorderRadius.circular(12),
                onTap: item.isFull ? null : () => onChoose(item),
                child: Container(
                  width: 68,
                  decoration: BoxDecoration(
                    color: selected ? Palette.primary : Palette.surface,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: selected ? Palette.primary : Palette.border),
                  ),
                  child: Opacity(
                    opacity: item.isFull ? 0.45 : 1,
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Text(DateFormat('EEE').format(item.opens), style: TextStyle(color: colour, fontSize: 12)),
                      Text(DateFormat('d').format(item.opens),
                          style: TextStyle(color: colour, fontSize: 20, fontWeight: FontWeight.w800)),
                      Text(item.isFull ? 'Full' : '${item.serialsLeft} left', style: TextStyle(color: colour, fontSize: 12)),
                    ]),
                  ),
                ),
              ),
            );
          },
        ),
      ),
      if (day != null) ...[
        const SizedBox(height: 12),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: Palette.primaryTint, borderRadius: BorderRadius.circular(12)),
          child: Column(children: [
            _Line('Chamber opens', formatTime(day.opens)),
            _Line('Your serial', 'Serial ${day.nextSerial}', strong: true),
            _Line('Your turn', 'About ${formatTime(day.turn)}'),
            _Line('Serials left', '${day.serialsLeft} of ${day.maxSerials}'),
          ]),
        ),
      ],
      const SizedBox(height: 8),
      const Text(
        'The doctor sees patients in serial order. Your turn time is an estimate, so come a little early.',
        style: TextStyle(color: Palette.muted),
      ),
    ]);
  }
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.strong = false});

  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [
          Expanded(child: Text(label, style: const TextStyle(color: Palette.muted))),
          Text(value, style: TextStyle(fontWeight: strong ? FontWeight.w800 : FontWeight.w600, fontSize: strong ? 18 : 14)),
        ]),
      );
}
