import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';

/// A doctor's public profile and its review status.
class PracticeScreen extends StatelessWidget {
  const PracticeScreen({super.key});

  Future<(Doctor?, List<Specialty>)> _load() async =>
      (await Api.instance.myDoctorProfile(), await Api.instance.specialties());

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Your practice')),
        body: Loader<(Doctor?, List<Specialty>)>(
          load: _load,
          builder: (context, data, reload) => _PracticeForm(doctor: data.$1, specialties: data.$2, onSaved: reload),
        ),
      );
}

class _PracticeForm extends StatefulWidget {
  const _PracticeForm({required this.doctor, required this.specialties, required this.onSaved});

  final Doctor? doctor;
  final List<Specialty> specialties;
  final Future<void> Function() onSaved;

  @override
  State<_PracticeForm> createState() => _PracticeFormState();
}

class _PracticeFormState extends State<_PracticeForm> {
  final _form = GlobalKey<FormState>();
  late final _bio = TextEditingController(text: widget.doctor?.bio ?? '');
  late final _qualifications = TextEditingController(text: widget.doctor?.qualifications.join(', ') ?? '');
  late final _years = TextEditingController(text: '${widget.doctor?.yearsExperience ?? ''}');
  late final _fee = TextEditingController(text: widget.doctor?.consultationFee?.round().toString() ?? '');
  late final _clinic = TextEditingController(text: widget.doctor?.clinicName ?? '');
  late final _city = TextEditingController(text: widget.doctor?.city ?? '');
  late final Set<String> _chosen = {...?widget.doctor?.specialties.map((s) => s.id)};
  bool _busy = false;

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    if (_chosen.isEmpty) {
      showMessage(context, 'Choose at least one specialty');
      return;
    }
    setState(() => _busy = true);
    try {
      await Api.instance.saveDoctorProfile({
        'bio': _bio.text.trim().isEmpty ? null : _bio.text.trim(),
        'qualifications': _qualifications.text.split(',').map((q) => q.trim()).where((q) => q.isNotEmpty).toList(),
        'years_experience': int.parse(_years.text.trim()),
        'consultation_fee': double.parse(_fee.text.trim()),
        'clinic_name': _clinic.text.trim().isEmpty ? null : _clinic.text.trim(),
        'city': _city.text.trim(),
        'specialty_ids': _chosen.toList(),
      }, exists: widget.doctor != null);
      if (mounted) showMessage(context, 'Saved. Changes to your details are reviewed before patients see them.');
      await widget.onSaved();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final doctor = widget.doctor;
    return Form(
      key: _form,
      child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
        _StatusCard(status: doctor?.verificationStatus),
        const SectionTitle('Specialties'),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final specialty in widget.specialties)
            FilterChip(
              label: Text(specialty.name),
              // The theme's picked style is only read by single-choice chips
              labelStyle: _chosen.contains(specialty.id) ? Theme.of(context).chipTheme.secondaryLabelStyle : null,
              selected: _chosen.contains(specialty.id),
              onSelected: (on) => setState(() => on ? _chosen.add(specialty.id) : _chosen.remove(specialty.id)),
            ),
        ]),
        const SectionTitle('Details'),
        TextFormField(
          controller: _qualifications,
          decoration: const InputDecoration(labelText: 'Qualifications', hintText: 'MBBS, FCPS (Medicine)'),
        ),
        const SizedBox(height: 12),
        Row(children: [
          Expanded(
            child: TextFormField(
              controller: _years,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Years of experience'),
              validator: (value) => int.tryParse((value ?? '').trim()) == null ? 'Enter a number' : null,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: TextFormField(
              controller: _fee,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(labelText: 'Fee (৳)'),
              validator: (value) => double.tryParse((value ?? '').trim()) == null ? 'Enter a fee' : null,
            ),
          ),
        ]),
        const SizedBox(height: 12),
        TextFormField(controller: _clinic, decoration: const InputDecoration(labelText: 'Hospital or chamber')),
        const SizedBox(height: 12),
        TextFormField(
          controller: _city,
          decoration: const InputDecoration(labelText: 'City'),
          validator: (value) => (value ?? '').trim().isEmpty ? 'Enter your city' : null,
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _bio,
          minLines: 3,
          maxLines: 6,
          decoration: const InputDecoration(labelText: 'About you', alignLabelWithHint: true),
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _busy ? null : _save, child: Text(doctor == null ? 'Create my profile' : 'Save changes')),
        const SizedBox(height: 12),
        const Text(
          'Upload your BMDC registration and degree certificates on the Chikitsync website, '
          'so an admin can verify you.',
          style: TextStyle(color: Palette.muted),
        ),
      ]),
    );
  }
}

class _StatusCard extends StatelessWidget {
  const _StatusCard({required this.status});

  final String? status;

  @override
  Widget build(BuildContext context) {
    final (String title, String body) = switch (status) {
      null => ('Set up your profile', 'Fill in your details so patients can find you.'),
      'approved' => ('You are verified', 'Patients can find you and book your open times.'),
      'pending' => ('Awaiting review', 'An admin is checking your details. Patients see you once approved.'),
      'rejected' => ('Not approved', 'Update your details and they will be reviewed again.'),
      _ => ('Suspended', 'Patients cannot see you right now. Contact Chikitsync.'),
    };
    // Half the flower is sewn while the team checks, and all of it once they are done
    final done = switch (status) {
      'approved' => petals,
      'pending' => petals ~/ 2,
      _ => 0,
    };
    return Masthead(title: title, body: body, art: Lotus(done: done));
  }
}
