import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Pay the deposit by bKash or Nagad, then send the transaction ID. An admin checks it.
/// Pops with true once the ID is sent.
class PayDepositScreen extends StatelessWidget {
  const PayDepositScreen({super.key, required this.appointment});

  final Appointment appointment;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Pay your deposit')),
        body: Loader<PaymentInfo>(
          load: Api.instance.paymentInfo,
          builder: (context, info, _) => _PayForm(appointment: appointment, info: info),
        ),
      );
}

class _PayForm extends StatefulWidget {
  const _PayForm({required this.appointment, required this.info});

  final Appointment appointment;
  final PaymentInfo info;

  @override
  State<_PayForm> createState() => _PayFormState();
}

class _PayFormState extends State<_PayForm> {
  final _form = GlobalKey<FormState>();
  final _sender = TextEditingController();
  final _transaction = TextEditingController();
  String _method = 'bkash';
  bool _busy = false;

  String get _methodName => _method == 'bkash' ? 'bKash' : 'Nagad';

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.instance.payDeposit(
        widget.appointment.id,
        method: _method,
        senderNumber: _sender.text,
        transactionId: _transaction.text,
      );
      if (!mounted) return;
      showMessage(context, 'Payment sent. An admin will check it and confirm your visit.');
      Navigator.pop(context, true);
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.appointment;
    final amount = formatFee(a.depositBdt?.toDouble());
    final text = Theme.of(context).textTheme;
    return Form(
      key: _form,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(a.doctorName ?? 'Your doctor', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              if (a.serialNo != null)
                Text('Serial ${a.serialNo}', style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18)),
              if (a.opens != null)
                Text('Chamber opens ${formatDateTime(a.opens!)}', style: const TextStyle(color: Palette.muted)),
              const SizedBox(height: 12),
              Text('Deposit now (${widget.info.depositPercent}%)', style: const TextStyle(color: Palette.muted)),
              Text(amount, style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800)),
              const Text('You pay the rest of the fee at the visit.', style: TextStyle(color: Palette.muted)),
            ]),
          ),
        ),
        if (a.holdExpiresAt != null) ...[
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Palette.warningTint, borderRadius: BorderRadius.circular(12)),
            child: Text(
              'Your time is held until ${formatTime(a.holdExpiresAt!)}. If no payment arrives by then, it is released.',
              style: const TextStyle(color: Palette.warning),
            ),
          ),
        ],
        const SectionTitle('Pay with'),
        SegmentedButton<String>(
          segments: const [
            ButtonSegment(value: 'bkash', label: Text('bKash')),
            ButtonSegment(value: 'nagad', label: Text('Nagad')),
          ],
          selected: {_method},
          onSelectionChanged: (choice) => setState(() => _method = choice.first),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(color: Palette.surface, borderRadius: BorderRadius.circular(16)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text('1. Open $_methodName and choose Send money.'),
            const SizedBox(height: 8),
            Text('2. Send exactly $amount to:'),
            const SizedBox(height: 4),
            Row(children: [
              Expanded(
                child: Text(widget.info.payToNumber,
                    style: text.headlineSmall?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1)),
              ),
              TextButton.icon(
                icon: const Icon(Icons.copy, size: 18),
                label: const Text('Copy'),
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: widget.info.payToNumber));
                  showMessage(context, 'Number copied');
                },
              ),
            ]),
            const SizedBox(height: 8),
            Text('3. $_methodName shows a transaction ID. Enter it below.'),
          ]),
        ),
        const SizedBox(height: 16),
        TextFormField(
          controller: _sender,
          keyboardType: TextInputType.phone,
          decoration: InputDecoration(labelText: 'Your $_methodName number', hintText: '01712345678'),
          validator: (value) => RegExp(r'^(\+?88)?01[3-9]\d{8}$').hasMatch((value ?? '').replaceAll(RegExp(r'[\s-]'), ''))
              ? null
              : 'Enter the 11 digit number you sent from',
        ),
        const SizedBox(height: 12),
        TextFormField(
          controller: _transaction,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(labelText: 'Transaction ID', hintText: '8N7A6D5EKL'),
          validator: (value) => RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch((value ?? '').replaceAll(' ', ''))
              ? null
              : 'Enter the ID exactly as your app shows it',
        ),
        const SizedBox(height: 20),
        FilledButton(onPressed: _busy ? null : _submit, child: Text(_busy ? 'Sending…' : 'Send for checking')),
        const SizedBox(height: 12),
        Text(
          'If you cancel a confirmed visit, ${widget.info.patientRefundPercent}% of your deposit comes back within '
          '${widget.info.refundHours} hours. If the doctor cancels, all of it does.',
          style: const TextStyle(color: Palette.muted),
        ),
      ]),
    );
  }
}
