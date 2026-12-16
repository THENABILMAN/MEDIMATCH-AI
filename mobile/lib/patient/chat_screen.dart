import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../config.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import '../widgets/stages.dart';
import 'account_screen.dart';
import 'doctor_detail_screen.dart';

/// The conversation with Medi, the AI assistant.
class ChatScreen extends StatelessWidget {
  const ChatScreen({super.key, required this.onBooked});

  final VoidCallback onBooked;

  @override
  Widget build(BuildContext context) {
    final profile = AuthScope.of(context).profile!;
    if (profile.aiConsentAt == null) return const _Consent();
    return _Chat(onBooked: onBooked);
  }
}

class _Consent extends StatefulWidget {
  const _Consent();

  @override
  State<_Consent> createState() => _ConsentState();
}

class _ConsentState extends State<_Consent> {
  bool _busy = false;

  Future<void> _agree() async {
    setState(() => _busy = true);
    final auth = AuthScope.of(context);
    try {
      await Api.instance.updateMe(aiConsent: true);
      await auth.refresh();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Wordmark(), actions: const [AccountButton()]),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
        const Masthead(title: 'Before you chat with Medi', art: Lotus()),
        const SizedBox(height: 20),
        const Text(
          'Medi is an AI assistant. It asks about your symptoms, tells you what is most likely '
          'going on, and suggests doctors. It can be wrong, it does not prescribe, and a doctor '
          'always has the final word.',
        ),
        const SizedBox(height: 12),
        const Text(
          'Your chats are saved to your account so you can come back to them. You can delete '
          'them at any time from Account.',
          style: TextStyle(color: Palette.muted),
        ),
        const SizedBox(height: 12),
        const _EmergencyLine(),
        const SizedBox(height: 24),
        FilledButton(onPressed: _busy ? null : _agree, child: const Text('I understand, start chatting')),
      ]),
    );
  }
}

class _Chat extends StatefulWidget {
  const _Chat({required this.onBooked});

  final VoidCallback onBooked;

  @override
  State<_Chat> createState() => _ChatState();
}

class _ChatState extends State<_Chat> {
  final _input = TextEditingController();
  final _scroll = ScrollController();
  String? _conversationId;
  List<ChatMessage> _messages = [];
  List<String> _chips = [];
  ChatNotes? _notes;
  bool _loading = true;
  bool _sending = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _open();
  }

  /// Opens the latest conversation, or starts the first one.
  Future<void> _open({bool fresh = false}) async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final existing = fresh ? <Conversation>[] : await Api.instance.conversations();
      final conversation = existing.isNotEmpty ? existing.first : await Api.instance.newConversation();
      final history = await Api.instance.history(conversation.id);
      setState(() {
        _conversationId = conversation.id;
        _messages = history.messages;
        _notes = history.notes;
        _chips = [];
      });
      _toBottom();
    } on ApiError catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _send(String text) async {
    final content = text.trim();
    if (content.isEmpty || _sending || _conversationId == null) return;
    final pending = ChatMessage(id: 'pending', fromPatient: true, content: content);
    setState(() {
      _messages = [..._messages, pending];
      _chips = [];
      _sending = true;
      _input.clear();
    });
    _toBottom();
    try {
      final reply = await Api.instance.send(_conversationId!, content);
      setState(() {
        _messages = [..._messages, reply.message];
        _chips = reply.chips;
        _notes = reply.notes ?? _notes;
      });
    } on ApiError catch (error) {
      // Nothing was saved, so the message goes back in the box to try again
      setState(() {
        _messages = _messages.where((message) => message != pending).toList();
        _input.text = content;
      });
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _sending = false);
      _toBottom();
    }
  }

  void _toBottom() => WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scroll.hasClients) {
          _scroll.animateTo(_scroll.position.maxScrollExtent,
              duration: const Duration(milliseconds: 300), curve: Curves.easeOutCubic);
        }
      });

  Future<void> _newChat() async {
    if (await confirm(context, title: 'Start a new chat?', body: 'Your current chat stays saved in your account.', action: 'New chat')) {
      await _open(fresh: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Wordmark(),
        actions: [
          IconButton(tooltip: 'New chat', onPressed: _loading ? null : _newChat, icon: const Icon(Icons.add_comment_outlined)),
          const AccountButton(),
        ],
      ),
      body: Column(children: [
        // The keyboard needs the room more
        if (!_loading && _error == null && MediaQuery.viewInsetsOf(context).bottom == 0) MediNotes(_notes),
        const _EmergencyBar(),
        Expanded(child: _body()),
        if (_chips.isNotEmpty && !_sending) _ChipRow(chips: _chips, onTap: _send),
        _Composer(controller: _input, sending: _sending, onSend: () => _send(_input.text)),
      ]),
    );
  }

  Widget _body() {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_error != null) return ErrorView(message: _error!, onRetry: _open);
    return ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      itemCount: _messages.length + (_sending ? 1 : 0),
      itemBuilder: (context, index) {
        if (index == _messages.length) return const _Thinking();
        return _MessageView(message: _messages[index], onBooked: widget.onBooked);
      },
    );
  }
}

class _MessageView extends StatelessWidget {
  const _MessageView({required this.message, required this.onBooked});

  final ChatMessage message;
  final VoidCallback onBooked;

  @override
  Widget build(BuildContext context) {
    if (message.safetyKind == 'self_harm') return _CrisisCard(text: message.content);
    if (message.isEmergency) return _EmergencyCard(text: message.content);
    if (message.fromPatient) {
      return Align(
        alignment: Alignment.centerRight,
        child: _Bubble(color: Palette.primary, textColor: Colors.white, child: Text(message.content, style: const TextStyle(color: Colors.white, height: 1.4))),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Align(
        alignment: Alignment.centerLeft,
        child: _Bubble(
          color: Palette.aiTint,
          textColor: Palette.ink,
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Medi · AI', style: TextStyle(color: Palette.ai, fontSize: 12, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(message.content, style: const TextStyle(height: 1.4)),
          ]),
        ),
      ),
      if (message.recommendations.isNotEmpty) ...[
        const Padding(
          padding: EdgeInsets.fromLTRB(4, 4, 4, 8),
          child: Text('Doctors for you', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
        ),
        for (final doctor in message.recommendations) _RecommendationCard(doctor: doctor, onBooked: onBooked),
      ],
    ]);
  }
}

class _Bubble extends StatelessWidget {
  const _Bubble({required this.color, required this.textColor, required this.child});

  final Color color;
  final Color textColor;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 6),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width * 0.8),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(18)),
        child: child,
      );
}

class _RecommendationCard extends StatelessWidget {
  const _RecommendationCard({required this.doctor, required this.onBooked});

  final Recommendation doctor;
  final VoidCallback onBooked;

  @override
  Widget build(BuildContext context) {
    final place = [doctor.clinicName, doctor.city].whereType<String>().join(', ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () async {
            final booked = await Navigator.push<bool>(
              context,
              MaterialPageRoute(builder: (_) => DoctorDetailScreen(doctorId: doctor.id)),
            );
            if (booked == true) onBooked();
          },
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Initials(doctor.fullName),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(doctor.fullName, style: Headings.small),
                    Text([doctor.specialties.join(', '), place].where((part) => part.isNotEmpty).join(' · '),
                        style: const TextStyle(color: Palette.muted)),
                  ]),
                ),
                const Icon(Icons.chevron_right, color: Palette.muted),
              ]),
              const SizedBox(height: 8),
              Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                if (!doctor.onlineBooking) Tag.notVerified,
                Text(
                  doctor.onlineBooking
                      ? (doctor.soonestSlot != null ? 'Soonest ${formatDateTime(doctor.soonestSlot!)}' : 'Book online')
                      : 'Contact the hospital to book',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                Text(formatFee(doctor.consultationFee), style: const TextStyle(color: Palette.muted)),
              ]),
            ]),
          ),
        ),
      ),
    );
  }
}

class _EmergencyCard extends StatelessWidget {
  const _EmergencyCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Palette.dangerTint,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: Palette.danger, width: 1.5),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.warning_amber_rounded, color: Palette.danger),
            SizedBox(width: 8),
            Text('This may be an emergency', style: TextStyle(color: Palette.danger, fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 8),
          Text(text, style: const TextStyle(height: 1.4)),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: dangerButton,
            onPressed: callEmergency,
            icon: const Icon(Icons.call),
            label: const Text('Call ${Config.emergencyNumber} now'),
          ),
        ]),
      );
}

class _CrisisCard extends StatelessWidget {
  const _CrisisCard({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.symmetric(vertical: 8),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Palette.surface, borderRadius: BorderRadius.circular(16), border: Border.all(color: Palette.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Row(children: [
            Icon(Icons.favorite_outline, color: Palette.ai),
            SizedBox(width: 8),
            Text("You don't have to face this alone", style: TextStyle(fontWeight: FontWeight.w800)),
          ]),
          const SizedBox(height: 8),
          Text(text, style: const TextStyle(height: 1.4)),
          const SizedBox(height: 12),
          OutlinedButton.icon(onPressed: callEmergency, icon: const Icon(Icons.call), label: const Text('Call ${Config.emergencyNumber}')),
        ]),
      );
}

class _Thinking extends StatelessWidget {
  const _Thinking();

  @override
  Widget build(BuildContext context) => const Align(
        alignment: Alignment.centerLeft,
        child: _Bubble(
          color: Palette.aiTint,
          textColor: Palette.ink,
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Palette.ai)),
            SizedBox(width: 10),
            Text('Medi is thinking…', style: TextStyle(color: Palette.ai)),
          ]),
        ),
      );
}

class _ChipRow extends StatelessWidget {
  const _ChipRow({required this.chips, required this.onTap});

  final List<String> chips;
  final ValueChanged<String> onTap;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 48,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
          itemCount: chips.length,
          separatorBuilder: (_, _) => const SizedBox(width: 8),
          itemBuilder: (context, index) => ActionChip(label: Text(chips[index]), onPressed: () => onTap(chips[index])),
        ),
      );
}

class _Composer extends StatelessWidget {
  const _Composer({required this.controller, required this.sending, required this.onSend});

  final TextEditingController controller;
  final bool sending;
  final VoidCallback onSend;

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(
              child: TextField(
                controller: controller,
                minLines: 1,
                maxLines: 5,
                textCapitalization: TextCapitalization.sentences,
                textInputAction: TextInputAction.send,
                onSubmitted: (_) => onSend(),
                decoration: const InputDecoration(hintText: 'Tell Medi how you feel…'),
              ),
            ),
            const SizedBox(width: 8),
            IconButton.filled(
              tooltip: 'Send',
              onPressed: sending ? null : onSend,
              style: IconButton.styleFrom(
                backgroundColor: Palette.action,
                foregroundColor: Palette.ink,
                minimumSize: const Size.square(50),
                shape: const RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(14))),
              ),
              icon: const Icon(Icons.arrow_upward),
            ),
          ]),
        ),
      );
}

class _EmergencyBar extends StatelessWidget {
  const _EmergencyBar();

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(16, 0, 16, 4),
        child: _EmergencyLine(),
      );
}

class _EmergencyLine extends StatelessWidget {
  const _EmergencyLine();

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: callEmergency,
        child: const Text.rich(
          TextSpan(style: TextStyle(color: Palette.muted, fontSize: 12), children: [
            TextSpan(text: 'AI can be wrong. In an emergency, '),
            TextSpan(text: 'call ${Config.emergencyNumber}', style: TextStyle(color: Palette.danger, fontWeight: FontWeight.w700)),
            TextSpan(text: '.'),
          ]),
        ),
      );
}
