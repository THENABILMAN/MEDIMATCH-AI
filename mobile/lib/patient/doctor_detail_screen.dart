import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'pay_deposit_screen.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// One doctor, with their open times. Pops with true after a booking.
class DoctorDetailScreen extends StatelessWidget {
  const DoctorDetailScreen({super.key, required this.doctorId});

  final String doctorId;

  Future<(Doctor, List<Slot>)> _load() async {
    final doctor = await Api.instance.doctor(doctorId);
    final slots = doctor.isDirectory ? <Slot>[] : await Api.instance.doctorSlots(doctorId);
    return (doctor, slots);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Doctor')),
        body: Loader<(Doctor, List<Slot>)>(
          load: _load,
          builder: (context, data, reload) => _Details(doctor: data.$1, slots: data.$2, reload: reload),
        ),
      );
}

class _Details extends StatefulWidget {
  const _Details({required this.doctor, required this.slots, required this.reload});

  final Doctor doctor;
  final List<Slot> slots;
  final Future<void> Function() reload;

  @override
  State<_Details> createState() => _DetailsState();
}

class _DetailsState extends State<_Details> {
  Slot? _chosen;
  bool _booking = false;

  Future<void> _book() async {
    final slot = _chosen!;
    final ok = await confirm(
      context,
      title: 'Book this time?',
      body: '${widget.doctor.fullName}\n${formatDateTime(slot.start)}',
      action: 'Book',
    );
    if (!ok || !mounted) return;
    setState(() => _booking = true);
    try {
      final appointment = await Api.instance.book(slot.id);
      if (!mounted) return;
      showMessage(context, 'Your time is held. Pay the deposit to confirm it.');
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
          if (doctor.isDirectory) _DirectoryNote(doctor: doctor) else _SlotPicker(slots: widget.slots, chosen: _chosen, onChoose: (slot) => setState(() => _chosen = slot)),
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
                child: Text(_chosen == null ? 'Choose a time' : 'Book ${formatDateTime(_chosen!.start)}'),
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

class _SlotPicker extends StatelessWidget {
  const _SlotPicker({required this.slots, required this.chosen, required this.onChoose});

  final List<Slot> slots;
  final Slot? chosen;
  final ValueChanged<Slot> onChoose;

  @override
  Widget build(BuildContext context) {
    final open = slots.where((slot) => !slot.isBooked && slot.start.isAfter(DateTime.now())).toList()
      ..sort((a, b) => a.start.compareTo(b.start));
    if (open.isEmpty) {
      return const Padding(
        padding: EdgeInsets.only(top: 24),
        child: EmptyView(icon: Icons.event_busy, title: 'No open times right now', body: 'Check back soon.'),
      );
    }
    final byDay = <String, List<Slot>>{};
    for (final slot in open) {
      byDay.putIfAbsent(formatDay(slot.start), () => []).add(slot);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const SectionTitle('Choose a time'),
      for (final day in byDay.entries) ...[
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 8, 4, 6),
          child: Text(day.key, style: const TextStyle(color: Palette.muted, fontWeight: FontWeight.w600)),
        ),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final slot in day.value)
            ChoiceChip(
              label: Text(formatTime(slot.start)),
              selected: slot.id == chosen?.id,
              selectedColor: Palette.primary,
              labelStyle: TextStyle(color: slot.id == chosen?.id ? Colors.white : Palette.ink, fontWeight: FontWeight.w600),
              showCheckmark: false,
              onSelected: (_) => onChoose(slot),
            ),
        ]),
      ],
    ]);
  }
}
