import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../widgets/common.dart';
import '../widgets/desk.dart';

/// A patient's chats with the chambers of their doctors.
class MessagesScreen extends StatefulWidget {
  const MessagesScreen({super.key});

  @override
  State<MessagesScreen> createState() => _MessagesScreenState();
}

class _MessagesScreenState extends State<MessagesScreen> {
  int _version = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Messages')),
        body: Loader<List<DeskThread>>(
          key: ValueKey(_version),
          load: Api.instance.deskThreads,
          builder: (context, threads, reload) => DeskThreadList(
            threads: threads,
            asPatient: true,
            onRefresh: reload,
            onOpen: (thread) async {
              await Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DeskChatScreen(threadId: thread.id, title: 'Chamber of ${thread.doctorName}', asPatient: true),
                ),
              );
              setState(() => _version++);
            },
          ),
        ),
      );
}
