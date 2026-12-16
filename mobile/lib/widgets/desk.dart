import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import 'cloth.dart';
import 'common.dart';

/// What the chamber says about the day, as one line for the patient. Empty when there is no news.
String chamberLine(Appointment a) {
  if (a.status != 'booked' && a.status != 'pending_payment') return '';
  final back = a.backAt;
  final parts = <String>[
    switch (a.chamberStatus) {
      'in_chamber' => 'The doctor is in the chamber.',
      'done' => 'The doctor has finished for today.',
      'on_break' when back != null => 'The doctor is on a break, back about ${formatTime(back)}.',
      'away' when back != null => 'The doctor is away, back about ${formatTime(back)}.',
      _ => '',
    },
    if (a.delayMinutes > 0) 'Running ${a.delayMinutes} minute${a.delayMinutes == 1 ? '' : 's'} late.',
    if (a.chamberNote != null && a.chamberNote!.isNotEmpty) a.chamberNote!,
  ];
  return parts.where((part) => part.isNotEmpty).join(' ');
}

/// A Dhaka date as YYYY-MM-DD.
String dhakaDay(DateTime moment) {
  final d = moment.toUtc().add(const Duration(hours: 6));
  return '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
}

/// A chat between a patient and a doctor's chamber. It checks for new messages every few seconds.
class DeskChatScreen extends StatefulWidget {
  const DeskChatScreen({super.key, required this.threadId, required this.title, required this.asPatient, this.poll = true});

  final String threadId;
  final String title;

  /// Which side of the chat this phone is on
  final bool asPatient;

  /// Off in tests, which cannot wait on a timer
  final bool poll;

  @override
  State<DeskChatScreen> createState() => _DeskChatScreenState();
}

class _DeskChatScreenState extends State<DeskChatScreen> {
  final _text = TextEditingController();
  final _scroll = ScrollController();
  List<DeskMessage>? _messages;
  String? _error;
  bool _sending = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _load();
    if (widget.poll) _timer = Timer.periodic(const Duration(seconds: 5), (_) => _load());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _text.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final messages = await Api.instance.deskMessages(widget.threadId);
      if (!mounted) return;
      final grew = messages.length != (_messages?.length ?? -1);
      setState(() {
        _messages = messages;
        _error = null;
      });
      if (grew) _toEnd();
    } on ApiError catch (error) {
      if (mounted && _messages == null) setState(() => _error = error.message);
    }
  }

  void _toEnd() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) _scroll.jumpTo(_scroll.position.maxScrollExtent);
      });

  Future<void> _send() async {
    final body = _text.text.trim();
    if (body.isEmpty) return;
    setState(() => _sending = true);
    try {
      final sent = await Api.instance.sendDeskMessage(widget.threadId, body);
      _text.clear();
      if (mounted) setState(() => _messages = [...?_messages, sent]);
      _toEnd();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  bool _mine(DeskMessage m) => widget.asPatient ? m.senderRole == 'patient' : m.senderRole != 'patient' && m.senderRole != 'notice';

  @override
  Widget build(BuildContext context) {
    final messages = _messages;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(children: [
        Expanded(
          child: _error != null
              ? ErrorView(message: _error!, onRetry: _load)
              : messages == null
                  ? const Center(child: CircularProgressIndicator())
                  : messages.isEmpty
                      ? EmptyView(
                          art: const Sewn(Picture.chat),
                          title: 'No messages yet',
                          body: widget.asPatient ? 'Ask the chamber anything about your visit. The doctor’s assistant replies here.' : null,
                        )
                      : ListView.builder(
                          controller: _scroll,
                          padding: const EdgeInsets.all(16),
                          itemCount: messages.length,
                          itemBuilder: (context, index) => _Bubble(message: messages[index], mine: _mine(messages[index])),
                        ),
        ),
        SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
            child: Row(children: [
              Expanded(
                child: TextField(
                  controller: _text,
                  minLines: 1,
                  maxLines: 4,
                  maxLength: 2000,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(hintText: 'Write a message', counterText: ''),
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filled(
                tooltip: 'Send',
                onPressed: _sending ? null : _send,
                icon: const Icon(Icons.send),
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.message, required this.mine});

  final DeskMessage message;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    if (message.senderRole == 'notice') {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Center(
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: Palette.primaryTint, borderRadius: BorderRadius.circular(12)),
            child: Text('${message.body}  ${formatTime(message.createdAt)}',
                textAlign: TextAlign.center, style: const TextStyle(color: Palette.muted, fontSize: 13)),
          ),
        ),
      );
    }
    final who = message.senderName ??
        switch (message.senderRole) {
          'patient' => 'Patient',
          'doctor' => 'Doctor',
          _ => 'Assistant',
        };
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: Container(
        margin: const EdgeInsets.symmetric(vertical: 4),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.78),
        decoration: BoxDecoration(
          color: mine ? Palette.primary : Palette.surface,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('$who · ${formatTime(message.createdAt)}',
              style: TextStyle(fontSize: 11, color: mine ? Colors.white70 : Palette.muted)),
          const SizedBox(height: 2),
          Text(message.body, style: TextStyle(color: mine ? Colors.white : Palette.ink)),
        ]),
      ),
    );
  }
}

/// A list of chats. A patient sees the doctor of each, the chamber sees the patient.
class DeskThreadList extends StatelessWidget {
  const DeskThreadList({super.key, required this.threads, required this.asPatient, required this.onOpen, required this.onRefresh});

  final List<DeskThread> threads;
  final bool asPatient;
  final void Function(DeskThread thread) onOpen;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    if (threads.isEmpty) {
      return RefreshIndicator(
        onRefresh: onRefresh,
        child: ListView(children: [
          const SizedBox(height: 120),
          EmptyView(
            art: const Sewn(Picture.chat),
            title: 'No messages yet',
            body: asPatient
                ? 'Once you have a serial, you can message the doctor’s chamber from your visits.'
                : 'When a patient with a serial writes to the chamber, the chat appears here.',
          ),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: onRefresh,
      child: ListView.separated(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        itemCount: threads.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final thread = threads[index];
          return Card(
            child: ListTile(
              onTap: () => onOpen(thread),
              leading: Initials(asPatient ? thread.doctorName : thread.patientName),
              title: Text(asPatient ? thread.doctorName : thread.patientName,
                  style: TextStyle(fontWeight: thread.unread ? FontWeight.w800 : FontWeight.w600)),
              subtitle: Text(thread.lastMessage ?? 'No messages yet', maxLines: 1, overflow: TextOverflow.ellipsis),
              trailing: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(formatDay(thread.lastMessageAt), style: const TextStyle(fontSize: 12, color: Palette.muted)),
                if (thread.unread) ...[
                  const SizedBox(height: 4),
                  const Badge(label: Text('New')),
                ],
              ]),
            ),
          );
        },
      ),
    );
  }
}
