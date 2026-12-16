import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/medicines.dart';
import '../widgets/stages.dart';

/// For each status: the next step, its button, and what is said once it is done.
const _steps = {
  'placed': ('accept', 'Accept order', 'Order accepted'),
  'accepted': ('pack', 'Mark as packed', 'Order packed'),
  'packed': ('send', 'Send for delivery', 'Order on the way'),
  'on_the_way': ('deliver', 'Mark as delivered', 'Order delivered'),
};

/// Checking, packing and delivering one order.
class PharmacyOrderScreen extends StatefulWidget {
  const PharmacyOrderScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<PharmacyOrderScreen> createState() => _PharmacyOrderScreenState();
}

class _PharmacyOrderScreenState extends State<PharmacyOrderScreen> {
  bool _busy = false;

  Future<void> _run(Future<void> Function() action, String done, Future<void> Function() reload) async {
    setState(() => _busy = true);
    try {
      await action();
      if (mounted) showMessage(context, done);
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    }
    // Also after a refusal, which usually means the patient cancelled meanwhile
    if (mounted) await reload();
    if (mounted) setState(() => _busy = false);
  }

  /// Money sent by hand may never have arrived, but that is only open until the order is accepted.
  bool _mayBeUnpaid(MedicineOrder order) => !order.isCash && order.acceptedAt == null;

  Future<void> _reject(MedicineOrder order, Future<void> Function() reload) async {
    final answer = await showDialog<_Answer>(
      context: context,
      builder: (_) => _AskDialog(
        title: 'Turn down this order?',
        body: 'The patient will see your reason.',
        label: 'Reason',
        hint: 'Such as: the prescription is not clear.',
        action: 'Turn down',
        tick: _mayBeUnpaid(order) ? 'The payment never arrived' : null,
        check: (text, _) => text.length < 3 ? 'Enter a reason.' : null,
      ),
    );
    if (answer == null || !mounted) return;
    await _run(
      () => Api.instance.rejectOrder(order.id, reason: answer.text, moneyReceived: !answer.ticked),
      'Order turned down',
      reload,
    );
  }

  Future<void> _refund(MedicineOrder order, Future<void> Function() reload) async {
    final answer = await showDialog<_Answer>(
      context: context,
      builder: (_) => _AskDialog(
        title: 'Send ${formatPrice(order.total)} back',
        body: 'Send it by ${methodNames[order.paymentMethod]} to ${order.senderNumber}, then enter the transaction ID.',
        label: 'Refund transaction ID',
        action: 'Save refund',
        tick: _mayBeUnpaid(order) ? 'The payment never arrived, so nothing is owed' : null,
        check: (text, never) => never || RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch(text)
            ? null
            : 'Enter the ID exactly as your app shows it',
      ),
    );
    if (answer == null || !mounted) return;
    await _run(
      () => Api.instance.refundOrder(order.id, transactionId: answer.ticked ? null : answer.text.toUpperCase()),
      'Refund recorded',
      reload,
    );
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Order')),
        body: Live<MedicineOrder>(
          load: () => Api.instance.pharmacyOrder(widget.orderId),
          builder: (context, order, reload) => Column(children: [
            Expanded(child: RefreshIndicator(onRefresh: reload, child: _details(order, reload))),
            ?_actions(order, reload),
          ]),
        ),
      );

  Widget _details(MedicineOrder order, Future<void> Function() reload) {
    final amount = formatPrice(order.total);
    final method = methodNames[order.paymentMethod];
    return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
      OrderHeading(order),
      if (order.paymentStatus == 'checking')
        WarningBox(
          'Check that $amount arrived from ${order.senderNumber} with ID ${order.transactionId} before you accept.',
        ),
      if (order.paymentStatus == 'refund_due') ...[
        WarningBox('$amount is owed back to ${order.senderNumber} by $method.'),
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: FilledButton(
            onPressed: _busy ? null : () => _refund(order, reload),
            child: const Text('Record refund'),
          ),
        ),
      ],
      Panel(title: 'Prescription', children: [
        if (order.sources.any((source) => source.isPhoto))
          const Text(
            'The photo is what counts. The lines below it were read by AI and can be wrong.',
            style: TextStyle(color: Palette.muted),
          ),
        for (final source in order.sources) ...[
          const SizedBox(height: 12),
          if (source.isPhoto)
            PrescriptionPhoto(key: ValueKey(source.id), id: source.id)
          else
            Text('Sent by ${source.doctorName ?? 'a doctor'} on Chikitsync',
                style: const TextStyle(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          for (final line in source.lines) Text(line),
        ],
      ]),
      Panel(title: 'Ordered', children: [OrderItems(order, flagUnprescribed: true)]),
      Panel(title: 'Deliver to', children: [
        Text(order.recipientName),
        Text(order.address),
        if (order.monthly) const Text('Buys this every month', style: TextStyle(color: Palette.muted)),
        if ((order.note ?? '').isNotEmpty) Text('Note: ${order.note}'),
        Text('$method · ${_payment(order)}', style: const TextStyle(color: Palette.muted)),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => launchUrl(Uri(scheme: 'tel', path: order.phone)),
          icon: const Icon(Icons.call_outlined),
          label: Text('Call ${order.phone}'),
        ),
      ]),
      OrderProgress(order),
    ]);
  }

  /// How the payment stands, in the pharmacy's words.
  static String _payment(MedicineOrder order) {
    final amount = formatPrice(order.total);
    return switch (order.paymentStatus) {
      'on_delivery' => 'Collect $amount',
      'checking' => 'Not checked yet',
      'refund_due' => '$amount to send back',
      _ => paymentText(order),
    };
  }

  Widget? _actions(MedicineOrder order, Future<void> Function() reload) {
    final next = _steps[order.status];
    if (next == null) return null;
    final (step, label, done) = next;
    return Material(
      color: Palette.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            FilledButton(
              onPressed: _busy ? null : () => _run(() => Api.instance.stepOrder(order.id, step), done, reload),
              child: Text(step == 'deliver' && order.isCash
                  ? 'Delivered, ${formatPrice(order.total)} collected'
                  : label),
            ),
            TextButton(onPressed: _busy ? null : () => _reject(order, reload), child: const Text('Turn down')),
          ]),
        ),
      ),
    );
  }
}

typedef _Answer = ({String text, bool ticked});

/// Asks for one line of text, and sometimes a tick.
class _AskDialog extends StatefulWidget {
  const _AskDialog({
    required this.title,
    required this.body,
    required this.label,
    required this.action,
    required this.check,
    this.hint,
    this.tick,
  });

  final String title;
  final String body;
  final String label;
  final String? hint;
  final String action;
  final String? tick;

  /// What is wrong with the answer, or null
  final String? Function(String text, bool ticked) check;

  @override
  State<_AskDialog> createState() => _AskDialogState();
}

class _AskDialogState extends State<_AskDialog> {
  final _text = TextEditingController();
  bool _ticked = false;
  String? _problem;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _text.text.trim();
    final problem = widget.check(text, _ticked);
    if (problem == null) {
      Navigator.pop(context, (text: text, ticked: _ticked));
    } else {
      setState(() => _problem = problem);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: Text(widget.title),
        content: SingleChildScrollView(
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(widget.body),
            const SizedBox(height: 16),
            TextField(
              key: const Key('ask-text'),
              controller: _text,
              maxLength: 300,
              decoration: InputDecoration(
                labelText: widget.label,
                helperText: widget.hint,
                errorText: _problem,
                errorMaxLines: 2,
                counterText: '',
              ),
            ),
            if (widget.tick != null)
              CheckboxListTile(
                value: _ticked,
                onChanged: (ticked) => setState(() => _ticked = ticked ?? false),
                title: Text(widget.tick!),
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
              ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Go back')),
          FilledButton(onPressed: _submit, child: Text(widget.action)),
        ],
      );
}
