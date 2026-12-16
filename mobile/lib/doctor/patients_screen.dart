import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import 'record_editor_screen.dart';

/// Everyone who booked or visited this doctor.
class PatientsScreen extends StatefulWidget {
  const PatientsScreen({super.key});

  @override
  State<PatientsScreen> createState() => _PatientsScreenState();
}

class _PatientsScreenState extends State<PatientsScreen> {
  final _search = TextEditingController();
  String _query = '';

  bool _matches(PatientSummary patient) {
    final text = '${patient.fullName} ${patient.phone ?? ''}'.toLowerCase();
    return _query.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).every(text.contains);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('My patients')),
        body: Loader<List<PatientSummary>>(
          load: Api.instance.myPatients,
          builder: (context, patients, reload) {
            if (patients.isEmpty) {
              return RefreshIndicator(
                onRefresh: reload,
                child: ListView(children: const [
                  SizedBox(height: 120),
                  EmptyView(
                    art: Sewn(Picture.person),
                    title: 'No patients yet',
                    body: 'Patients appear here once they book a visit with you and pay the deposit.',
                  ),
                ]),
              );
            }
            final visible = patients.where(_matches).toList();
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onChanged: (value) => setState(() => _query = value),
                  decoration: const InputDecoration(hintText: 'Search by name or phone', prefixIcon: Icon(Icons.search)),
                ),
                const SizedBox(height: 12),
                if (visible.isEmpty)
                  const EmptyView(art: Sewn(Picture.search), title: 'No patient matches'),
                for (final patient in visible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                        leading: Initials(patient.fullName),
                        title: Row(children: [
                          Flexible(child: Text(patient.fullName, style: const TextStyle(fontWeight: FontWeight.w700))),
                          if (patient.newReports > 0) ...[
                            const SizedBox(width: 8),
                            Tag('${patient.newReports} new ${patient.newReports == 1 ? 'report' : 'reports'}'),
                          ],
                        ]),
                        subtitle: Text([
                          patient.phone ?? '',
                          '${patient.visits} ${patient.visits == 1 ? 'visit' : 'visits'}',
                          if (patient.lastVisit != null) 'Last ${formatDay(patient.lastVisit!)}',
                          if (patient.nextVisit != null) 'Next ${formatDay(patient.nextVisit!)}',
                        ].where((p) => p.isNotEmpty).join(' · ')),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => PatientDetailScreen(patientId: patient.id)),
                          );
                          await reload();
                        },
                      ),
                    ),
                  ),
              ]),
            );
          },
        ),
      );
}

/// One patient's visits and every record written for them.
class PatientDetailScreen extends StatelessWidget {
  const PatientDetailScreen({super.key, required this.patientId});

  final String patientId;

  @override
  Widget build(BuildContext context) => Loader<PatientDetail>(
        load: () => Api.instance.patient(patientId),
        builder: (context, detail, reload) {
          Future<void> write({String? appointmentId}) async {
            await Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) => RecordEditorScreen(patient: detail, appointmentId: appointmentId),
              ),
            );
            await reload();
          }

          final p = detail.patient;
          return Scaffold(
            appBar: AppBar(title: Text(p.fullName)),
            floatingActionButton: FloatingActionButton.extended(
              onPressed: () => write(),
              icon: const Icon(Icons.edit_note),
              label: const Text('Write record'),
            ),
            body: RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 96), children: [
                Text(
                  [p.phone ?? '', '${p.visits} ${p.visits == 1 ? 'visit' : 'visits'}'].where((s) => s.isNotEmpty).join(' · '),
                  style: const TextStyle(color: Palette.muted),
                ),
                const SectionTitle('Records'),
                if (detail.records.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 4),
                    child: Text('Nothing sent yet. Write a prescription, tests to do or advice, and send it when it is ready.',
                        style: TextStyle(color: Palette.muted)),
                  ),
                for (final r in detail.records)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        title: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                          Text(formatDay(r.sentAt ?? r.createdAt), style: const TextStyle(fontWeight: FontWeight.w700)),
                          _RecordState(record: r),
                          if (r.reports.any((report) => report.seenAt == null)) const Tag('New report'),
                        ]),
                        subtitle: Text(r.summary.isEmpty ? 'Nothing written yet' : r.summary),
                        trailing: const Icon(Icons.chevron_right),
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => RecordEditorScreen(patient: detail, recordId: r.id)),
                          );
                          await reload();
                        },
                      ),
                    ),
                  ),
                const SectionTitle('Visits'),
                for (final visit in detail.visits)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Card(
                      child: ListTile(
                        title: Text(visit.start == null ? 'Time unavailable' : formatDateTime(visit.start!)),
                        subtitle: Text(visit.status == 'completed' ? 'Completed' : 'Booked'),
                        trailing: OutlinedButton(
                          onPressed: () => write(appointmentId: visit.appointmentId),
                          child: const Text('Write'),
                        ),
                      ),
                    ),
                  ),
              ]),
            ),
          );
        },
      );
}

class _RecordState extends StatelessWidget {
  const _RecordState({required this.record});

  final MedicalRecord record;

  @override
  Widget build(BuildContext context) {
    if (record.isDraft) return const Tag('Draft', color: Palette.warning, background: Palette.warningTint);
    if (record.replacedById != null) return const Tag('Replaced');
    return record.readAt != null
        ? const Tag('Read', color: Palette.success, background: Palette.successTint)
        : const Tag('Not opened yet');
  }
}
