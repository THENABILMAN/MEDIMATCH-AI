import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import '../widgets/pay_fields.dart';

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
  final _details = PayDetails();
  bool _busy = false;

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.instance.payDeposit(
        widget.appointment.id,
        method: _details.method,
        senderNumber: _details.sender.text,
        transactionId: _details.transaction.text,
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
    return Form(
      key: _form,
      child: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Cloth(
              radius: 0,
              child: Row(children: [
                Expanded(
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    heightFactor: 1,
                    child: Motif.quiet(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(a.doctorName ?? 'Your doctor', style: Headings.medium.copyWith(color: Colors.white)),
                        if (a.serialNo != null)
                          Text('Serial ${a.serialNo}', style: const TextStyle(fontWeight: FontWeight.w700)),
                        if (a.opens != null) Text('Chamber opens ${formatDateTime(a.opens!)}'),
                      ]),
                    ),
                  ),
                ),
                if (a.serialNo != null) ...[
                  const SizedBox(width: 24),
                  SizedBox(width: 72, height: 92, child: Motif(Numeral(a.serialNo!))),
                ],
              ]),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Deposit now (${widget.info.depositPercent}%)', style: const TextStyle(color: Palette.muted)),
                Text(amount, style: Headings.hero),
                const Text('You pay the rest of the fee at the visit.', style: TextStyle(color: Palette.muted)),
              ]),
            ),
          ]),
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
        PayFields(details: _details, amount: amount, payTo: widget.info.payToNumber),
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
