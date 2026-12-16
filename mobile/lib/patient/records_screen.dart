import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import '../widgets/record_view.dart';
import 'account_screen.dart';
import 'prescription_screen.dart';

/// Everything a patient's doctors have sent them.
class RecordsScreen extends StatelessWidget {
  const RecordsScreen({super.key, this.onChanged});

  /// Called after a record is opened, so the unread count can refresh
  final VoidCallback? onChanged;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Wordmark(), actions: const [AccountButton()]),
        body: Loader<List<MedicalRecord>>(
          load: Api.instance.myRecords,
          builder: (context, records, reload) {
            if (records.isEmpty) {
              return RefreshIndicator(
                onRefresh: reload,
                child: ListView(children: const [
                  SizedBox(height: 120),
                  EmptyView(
                    art: Sewn(Picture.record),
                    title: 'Nothing from your doctors yet',
                    body: 'After a visit, your doctor can send you a prescription, tests to do and advice.',
                  ),
                ]),
              );
            }
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                itemCount: records.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return const Padding(
                      padding: EdgeInsets.only(bottom: 8),
                      child: Masthead(
                        title: 'Records from your doctors',
                        body: 'Prescriptions, tests and advice they sent you.',
                        art: Sewn(Picture.record),
                      ),
                    );
                  }
                  final r = records[index - 1];
                  return Card(
                    child: ListTile(
                      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      leading: Initials(r.doctorName),
                      title: Row(children: [
                        Flexible(
                          child: Text(r.doctorName,
                              style: TextStyle(fontWeight: r.readAt == null ? FontWeight.w800 : FontWeight.w600)),
                        ),
                        if (r.readAt == null) ...[const SizedBox(width: 8), const Tag('New')],
                        if (r.replacedById != null) ...[const SizedBox(width: 8), const Tag('Replaced')],
                      ]),
                      subtitle: Text([if (r.sentAt != null) formatDay(r.sentAt!), r.summary]
                          .where((p) => p.isNotEmpty)
                          .join(' · ')),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => RecordDetailScreen(recordId: r.id)),
                        );
                        onChanged?.call();
                        await reload();
                      },
                    ),
                  );
                },
              ),
            );
          },
        ),
      );
}

/// One record, with the test reports sent back for it.
class RecordDetailScreen extends StatefulWidget {
  const RecordDetailScreen({super.key, required this.recordId, this.picker});

  final String recordId;

  /// Replaced in tests
  final ImagePicker? picker;

  @override
  State<RecordDetailScreen> createState() => _RecordDetailScreenState();
}

class _RecordDetailScreenState extends State<RecordDetailScreen> {
  late Future<MedicalRecord> _record = Api.instance.record(widget.recordId);
  bool _uploading = false;

  Future<void> _reload() async {
    final next = Api.instance.record(widget.recordId);
    setState(() => _record = next);
    await next.then((_) {}, onError: (_) {});
  }

  Future<void> _send(ImageSource source) async {
    final picker = widget.picker ?? ImagePicker();
    final photo = await picker.pickImage(source: source, maxWidth: 2400, imageQuality: 85);
    if (photo == null || !mounted) return;
    final note = await _askNote();
    if (note == null) return;

    setState(() => _uploading = true);
    try {
      await Api.instance.uploadReport(widget.recordId, bytes: await photo.readAsBytes(), fileName: photo.name, note: note);
      if (mounted) showMessage(context, 'Your report was sent to your doctor');
      await _reload();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<String?> _askNote() {
    final controller = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Note for your doctor'),
        content: TextField(
          controller: controller,
          maxLength: 500,
          decoration: const InputDecoration(hintText: 'For example, CBC from Popular Diagnostic'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(context, controller.text), child: const Text('Send')),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Record')),
        body: FutureBuilder<MedicalRecord>(
          future: _record,
          builder: (context, snapshot) {
            if (snapshot.hasError) return ErrorView(message: snapshot.error.toString(), onRetry: _reload);
            if (!snapshot.hasData) return const Center(child: CircularProgressIndicator());
            final r = snapshot.data!;
            return RefreshIndicator(
              onRefresh: _reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 32), children: [
                RecordView(
                  record: r,
                  onOpenRecord: (id) => Navigator.pushReplacement(
                    context,
                    MaterialPageRoute(builder: (_) => RecordDetailScreen(recordId: id)),
                  ),
                ),
                // A corrected record is replaced, so its medicines are no longer the ones to buy
                if (r.medicines.isNotEmpty && r.sentAt != null && r.replacedById == null) ...[
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    key: const Key('order-medicines'),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(builder: (_) => PrescriptionScreen.record(r.id)),
                    ),
                    icon: const Icon(Icons.medication_outlined),
                    label: const Text('Order these medicines'),
                  ),
                ],
                const SectionTitle('Test reports'),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Text(
                    r.tests.isNotEmpty
                        ? 'When your tests are done, send a photo of each result to your doctor here.'
                        : 'You can send your doctor a photo of any test result.',
                    style: const TextStyle(color: Palette.muted),
                  ),
                ),
                const SizedBox(height: 8),
                for (final report in r.reports)
                  Padding(padding: const EdgeInsets.only(bottom: 8), child: ReportTile(report: report)),
                const SizedBox(height: 4),
                if (_uploading)
                  const Center(child: Padding(padding: EdgeInsets.all(12), child: CircularProgressIndicator()))
                else
                  Wrap(spacing: 8, runSpacing: 8, children: [
                    FilledButton.icon(
                      key: const Key('report-camera'),
                      onPressed: () => _send(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Take a photo'),
                    ),
                    OutlinedButton.icon(
                      key: const Key('report-gallery'),
                      onPressed: () => _send(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('From gallery'),
                    ),
                  ]),
              ]),
            );
          },
        ),
      );
}
