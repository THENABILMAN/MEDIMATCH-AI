import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import 'cloth.dart';
import 'common.dart';

/// A record laid out like a printed prescription.
class RecordView extends StatelessWidget {
  const RecordView({super.key, required this.record, this.onOpenRecord});

  final MedicalRecord record;
  final void Function(String id)? onOpenRecord;

  @override
  Widget build(BuildContext context) {
    final r = record;
    final heading = Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    Widget section(String title, Widget child) => Padding(
          padding: const EdgeInsets.only(top: 16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Divider(height: 1),
            const SizedBox(height: 12),
            Text(title, style: heading),
            const SizedBox(height: 6),
            child,
          ]),
        );

    return StitchEdge(
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (r.replacedById != null) ...[
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Palette.warningTint, borderRadius: BorderRadius.circular(12)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Text('Your doctor corrected this record.',
                      style: TextStyle(color: Palette.warning, fontWeight: FontWeight.w700)),
                  if (onOpenRecord != null)
                    TextButton(
                      style: TextButton.styleFrom(padding: EdgeInsets.zero),
                      onPressed: () => onOpenRecord!(r.replacedById!),
                      child: const Text('Open the corrected version'),
                    ),
                ]),
              ),
              const SizedBox(height: 12),
            ],
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Initials(r.doctorName, size: 56),
              const SizedBox(width: 14),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.doctorName, style: Headings.medium),
                  for (final line in r.doctorDetails) Text(line, style: const TextStyle(color: Palette.muted)),
                ]),
              ),
            ]),
            const SizedBox(height: 14),
            Wrap(spacing: 16, runSpacing: 4, children: [
              Text('Patient: ${r.patientName}', style: const TextStyle(fontWeight: FontWeight.w600)),
              if (r.sentAt != null) Text('Date: ${formatDay(r.sentAt!)}') else const Tag('Draft', color: Palette.warning, background: Palette.warningTint),
              if (r.visitTime != null) Text('Visit: ${formatDay(r.visitTime!)}'),
            ]),
            if (r.replacesId != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('This corrects an earlier record.', style: const TextStyle(color: Palette.muted)),
              ),
            if ((r.diagnosis ?? '').isNotEmpty) section('What the doctor found', Text(r.diagnosis!)),
            if (r.medicines.isNotEmpty)
              section(
                'Medicines',
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final (index, m) in r.medicines.indexed)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        SizedBox(width: 24, child: Text('${index + 1}.', style: const TextStyle(color: Palette.muted))),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(m.name, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                            if (m.line.isNotEmpty) Text(m.line),
                            if (m.instructions.isNotEmpty) Text(m.instructions, style: const TextStyle(color: Palette.muted)),
                          ]),
                        ),
                      ]),
                    ),
                ]),
              ),
            if (r.tests.isNotEmpty)
              section(
                'Tests to do',
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  for (final t in r.tests)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(t.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                        if (t.note.isNotEmpty) Text(t.note, style: const TextStyle(color: Palette.muted)),
                      ]),
                    ),
                ]),
              ),
            if ((r.advice ?? '').isNotEmpty) section('Advice', Text(r.advice!)),
            if (r.followUpDate != null) section('Come back on', Text(formatDay(r.followUpDate!))),
            if ((r.privateNote ?? '').isNotEmpty) ...[
              const SizedBox(height: 16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(color: Palette.canvas, borderRadius: BorderRadius.circular(12)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Row(children: [
                    Icon(Icons.lock_outline, size: 16),
                    SizedBox(width: 4),
                    Text('Private note', style: TextStyle(fontWeight: FontWeight.w700)),
                  ]),
                  const SizedBox(height: 4),
                  Text(r.privateNote!),
                ]),
              ),
            ],
            const SizedBox(height: 16),
            const Text(
              'Take medicines exactly as written. If you feel worse or notice danger signs, call 999 or go to the nearest hospital.',
              style: TextStyle(color: Palette.muted, fontSize: 14),
            ),
          ]),
        ),
      ),
    );
  }
}

/// One test report. Tapping opens it in the phone's viewer.
class ReportTile extends StatefulWidget {
  const ReportTile({super.key, required this.report, this.showNew = false, this.onOpened});

  final LabReport report;
  final bool showNew;
  final VoidCallback? onOpened;

  @override
  State<ReportTile> createState() => _ReportTileState();
}

class _ReportTileState extends State<ReportTile> {
  bool _opening = false;

  Future<void> _open() async {
    setState(() => _opening = true);
    try {
      final url = await Api.instance.reportUrl(widget.report.id);
      await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      widget.onOpened?.call();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.report;
    return Card(
      child: ListTile(
        leading: const Icon(Icons.description_outlined),
        title: Row(children: [
          Flexible(child: Text(r.fileName, overflow: TextOverflow.ellipsis)),
          if (widget.showNew && r.seenAt == null) ...[const SizedBox(width: 8), const Tag('New')],
        ]),
        subtitle: Text([r.note, formatDay(r.createdAt)].whereType<String>().where((p) => p.isNotEmpty).join(' · ')),
        trailing: _opening
            ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
            : const Icon(Icons.open_in_new),
        onTap: _opening ? null : _open,
      ),
    );
  }
}
