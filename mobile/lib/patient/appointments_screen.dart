import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../doctor/record_editor_screen.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/desk.dart';
import 'account_screen.dart';
import 'messages_screen.dart';
import 'pay_deposit_screen.dart';

/// A patient's appointments, or a doctor's when `forDoctor` is set.
class AppointmentsScreen extends StatelessWidget {
  const AppointmentsScreen({super.key, this.forDoctor = false});

  final bool forDoctor;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('Appointments'),
          actions: [if (!forDoctor) ...const [_MessagesButton(), AccountButton()]],
        ),
        body: Loader<List<Appointment>>(
          load: Api.instance.myAppointments,
          builder: (context, appointments, reload) {
            final upcoming = appointments.where((a) => a.isUpcoming).toList()
              ..sort((a, b) => (a.start ?? DateTime(0)).compareTo(b.start ?? DateTime(0)));
            final past = appointments.where((a) => !a.isUpcoming).toList()
              ..sort((a, b) => (b.start ?? DateTime(0)).compareTo(a.start ?? DateTime(0)));
            if (appointments.isEmpty) {
              return RefreshIndicator(
                onRefresh: reload,
                child: ListView(children: [
                  const SizedBox(height: 120),
                  EmptyView(
                    icon: Icons.event_available_outlined,
                    title: 'No appointments yet',
                    body: forDoctor
                        ? 'Patients book the open times you add under Availability.'
                        : 'Chat with Medi or find a doctor to book one.',
                  ),
                ]),
              );
            }
            return RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 0, 16, 24), children: [
                if (upcoming.isNotEmpty) const SectionTitle('Upcoming'),
                for (final appointment in upcoming)
                  _AppointmentCard(appointment: appointment, forDoctor: forDoctor, onChanged: reload),
                if (past.isNotEmpty) const SectionTitle('Past and cancelled'),
                for (final appointment in past)
                  _AppointmentCard(appointment: appointment, forDoctor: forDoctor, onChanged: reload),
              ]),
            );
          },
        ),
      );
}

class _AppointmentCard extends StatefulWidget {
  const _AppointmentCard({required this.appointment, required this.forDoctor, required this.onChanged});

  final Appointment appointment;
  final bool forDoctor;
  final Future<void> Function() onChanged;

  @override
  State<_AppointmentCard> createState() => _AppointmentCardState();
}

class _AppointmentCardState extends State<_AppointmentCard> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String done) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showMessage(context, done);
      await widget.onChanged();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _cancel() async {
    final ok = await confirm(
      context,
      title: 'Cancel this appointment?',
      body: 'Your serial is released and the number is not given again.',
      action: 'Cancel appointment',
      danger: true,
    );
    if (ok) await _run(() => Api.instance.cancelAppointment(widget.appointment.id), 'Appointment cancelled');
  }

  Future<void> _messageChamber() async {
    final a = widget.appointment;
    setState(() => _busy = true);
    try {
      final thread = await Api.instance.openDeskThread(a.doctorId!);
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => DeskChatScreen(threadId: thread.id, title: 'Chamber of ${thread.doctorName}', asPatient: true),
        ),
      );
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  /// Opens the record editor for this visit, once the patient's history has loaded.
  Future<void> _writeRecord() async {
    setState(() => _busy = true);
    try {
      final detail = await Api.instance.patient(widget.appointment.patientId!);
      if (!mounted) return;
      setState(() => _busy = false);
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => RecordEditorScreen(patient: detail, appointmentId: widget.appointment.id),
        ),
      );
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted && _busy) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.appointment;
    final title = widget.forDoctor ? (a.patientName ?? 'Patient') : (a.doctorName ?? 'Doctor');
    final subtitle = widget.forDoctor
        ? (a.patientPhone ?? '')
        : [a.doctorSpecialties.join(', '), a.doctorPlace ?? ''].where((p) => p.isNotEmpty).join(' · ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16))),
              Tag.appointment(a.status),
            ]),
            if (subtitle.isNotEmpty) ...[const SizedBox(height: 2), Text(subtitle, style: const TextStyle(color: Palette.muted))],
            if (a.serialNo != null) ...[
              const SizedBox(height: 8),
              Row(children: [
                Text('Serial ${a.serialNo}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    [
                      if (a.opens != null) formatDay(a.opens!),
                      if (a.start != null) 'turn about ${formatTime(a.start!)}',
                    ].join(' · '),
                    style: const TextStyle(color: Palette.muted),
                  ),
                ),
              ]),
            ] else if (a.start != null) ...[
              const SizedBox(height: 8),
              Row(children: [
                const Icon(Icons.schedule, size: 18),
                const SizedBox(width: 6),
                Text(formatDateTime(a.start!), style: const TextStyle(fontWeight: FontWeight.w600)),
              ]),
            ],
            if (!widget.forDoctor && a.status == 'booked' && a.patientsAhead != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  a.patientsAhead == 0
                      ? 'Now serving serial ${a.nowServing}. It is your turn.'
                      : 'Now serving serial ${a.nowServing}. ${a.patientsAhead} ahead of you.',
                  style: const TextStyle(color: Palette.ai, fontWeight: FontWeight.w700),
                ),
              ),
            if (!widget.forDoctor && chamberLine(a).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(chamberLine(a), style: const TextStyle(color: Palette.warning, fontWeight: FontWeight.w700)),
              ),
            if (!widget.forDoctor) _PaymentLine(appointment: a),
            if (!widget.forDoctor && a.hasDesk && a.doctorId != null && a.isUpcoming)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: OutlinedButton.icon(
                  onPressed: _busy ? null : _messageChamber,
                  icon: const Icon(Icons.forum_outlined),
                  label: const Text('Message the chamber'),
                ),
              ),
            if (a.status == 'pending_payment' && !widget.forDoctor) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, children: [
                if (a.needsDeposit)
                  FilledButton(
                    onPressed: () async {
                      final paid = await Navigator.push<bool>(
                        context,
                        MaterialPageRoute(builder: (_) => PayDepositScreen(appointment: a)),
                      );
                      if (paid == true) await widget.onChanged();
                    },
                    child: const Text('Pay deposit'),
                  ),
                if (a.needsDeposit && !a.chamberOpened)
                  OutlinedButton(onPressed: _busy ? null : _cancel, child: const Text('Cancel')),
              ]),
            ],
            if (a.status == 'booked' || (widget.forDoctor && a.status == 'completed')) ...[
              const SizedBox(height: 12),
              Wrap(spacing: 8, runSpacing: 8, children: [
                if (widget.forDoctor && a.status == 'booked' && a.chamberOpened) ...[
                  FilledButton(
                    onPressed: _busy ? null : () => _run(() => Api.instance.completeAppointment(a.id), 'Marked as seen'),
                    child: const Text('Seen'),
                  ),
                  OutlinedButton(
                    onPressed: _busy ? null : () => _run(() => Api.instance.markNoShow(a.id), 'Marked as not coming'),
                    child: const Text('Didn’t come'),
                  ),
                ],
                if (widget.forDoctor && a.patientId != null)
                  OutlinedButton.icon(
                    onPressed: _busy ? null : _writeRecord,
                    icon: const Icon(Icons.edit_note),
                    label: const Text('Write record'),
                  ),
                if (a.status == 'booked' && !a.chamberOpened)
                  OutlinedButton(onPressed: _busy ? null : _cancel, child: const Text('Cancel')),
              ]),
            ],
          ]),
        ),
      ),
    );
  }
}


/// Where the deposit stands, including any refund.
class _PaymentLine extends StatelessWidget {
  const _PaymentLine({required this.appointment});

  final Appointment appointment;

  @override
  Widget build(BuildContext context) {
    final a = appointment;
    final p = a.payment;
    final (String text, Color color) = switch (p) {
      null when a.needsDeposit && a.holdExpiresAt != null => (
          'Pay ${formatFee(a.depositBdt?.toDouble())} by ${formatTime(a.holdExpiresAt!)} to keep this time.',
          Palette.warning
        ),
      null when a.cancelledBy == 'system' => ('Released because the deposit was not paid in time.', Palette.muted),
      null => ('', Palette.muted),
      Payment(status: 'pending') => (
          'Deposit ${formatFee(p.amountBdt.toDouble())} by ${p.methodName} is being checked.',
          Palette.warning
        ),
      Payment(status: 'rejected') => (p.reviewNote ?? 'The payment could not be found.', Palette.danger),
      Payment(refundBdt: final int refund, refundedAt: final DateTime _) => (
          '${formatFee(refund.toDouble())} refunded, ID ${p.refundTransactionId}.',
          Palette.success
        ),
      Payment(refundBdt: final int refund, refundDueBy: final DateTime due) => (
          '${formatFee(refund.toDouble())} will be refunded by ${formatDateTime(due)}.',
          Palette.warning
        ),
      _ => ('Deposit ${formatFee(p.amountBdt.toDouble())} paid by ${p.methodName}.', Palette.success),
    };
    if (text.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Text(text, style: TextStyle(color: color, fontWeight: FontWeight.w600)),
    );
  }
}


/// Opens the patient's chats with chambers, with a dot when one has something new.
class _MessagesButton extends StatefulWidget {
  const _MessagesButton();

  @override
  State<_MessagesButton> createState() => _MessagesButtonState();
}

class _MessagesButtonState extends State<_MessagesButton> {
  int _unread = 0;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final unread = await Api.instance.deskUnread();
      if (mounted) setState(() => _unread = unread);
    } on ApiError {
      // The dot is a hint; the list shows the real state
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Messages',
        onPressed: () async {
          await Navigator.push(context, MaterialPageRoute(builder: (_) => const MessagesScreen()));
          await _refresh();
        },
        icon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.forum_outlined)),
      );
}
