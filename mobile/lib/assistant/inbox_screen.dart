import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../widgets/common.dart';
import '../widgets/desk.dart';

/// Patients' chats with this doctor's chamber.
class InboxScreen extends StatefulWidget {
  const InboxScreen({super.key, required this.doctor, this.picker});

  final AssistedDoctor doctor;
  final Widget? picker;

  @override
  State<InboxScreen> createState() => _InboxScreenState();
}

class _InboxScreenState extends State<InboxScreen> {
  int _version = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Messages'), actions: [?widget.picker]),
        body: Loader<List<DeskThread>>(
          key: ValueKey(_version),
          load: () => Api.instance.deskInbox(widget.doctor.doctorId),
          builder: (context, threads, reload) => DeskThreadList(
            threads: threads,
            asPatient: false,
            onRefresh: reload,
            onOpen: (thread) async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DeskChatScreen(threadId: thread.id, title: thread.patientName, asPatient: false),
                ),
              );
              setState(() => _version++);
            },
          ),
        ),
      );
}
