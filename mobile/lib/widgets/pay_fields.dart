import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import 'common.dart';

/// What someone types after sending money by hand.
class PayDetails {
  String method = 'bkash';
  final sender = TextEditingController();
  final transaction = TextEditingController();

  void dispose() {
    sender.dispose();
    transaction.dispose();
  }
}

/// How to send [amount] to [payTo] by bKash or Nagad, and the fields that prove it.
/// It belongs inside a Form, which checks both fields.
class PayFields extends StatefulWidget {
  const PayFields({super.key, required this.details, required this.amount, required this.payTo});

  final PayDetails details;
  final String amount;
  final String payTo;

  @override
  State<PayFields> createState() => _PayFieldsState();
}

class _PayFieldsState extends State<PayFields> {
  @override
  Widget build(BuildContext context) {
    final methodName = widget.details.method == 'bkash' ? 'bKash' : 'Nagad';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      const SectionTitle('Pay with'),
      SegmentedButton<String>(
        segments: const [
          ButtonSegment(value: 'bkash', label: Text('bKash')),
          ButtonSegment(value: 'nagad', label: Text('Nagad')),
        ],
        selected: {widget.details.method},
        onSelectionChanged: (choice) => setState(() => widget.details.method = choice.first),
      ),
      const SizedBox(height: 16),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: Palette.surface, borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('1. Open $methodName and choose Send money.'),
          const SizedBox(height: 8),
          Text('2. Send exactly ${widget.amount} to:'),
          const SizedBox(height: 4),
          Row(children: [
            Expanded(
              child: Text(widget.payTo,
                  style: Theme.of(context)
                      .textTheme
                      .headlineSmall
                      ?.copyWith(fontWeight: FontWeight.w800, letterSpacing: 1)),
            ),
            TextButton.icon(
              icon: const Icon(Icons.copy, size: 18),
              label: const Text('Copy'),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: widget.payTo));
                showMessage(context, 'Number copied');
              },
            ),
          ]),
          const SizedBox(height: 8),
          Text('3. $methodName shows a transaction ID. Enter it below.'),
        ]),
      ),
      const SizedBox(height: 16),
      TextFormField(
        controller: widget.details.sender,
        keyboardType: TextInputType.phone,
        decoration: InputDecoration(labelText: 'Your $methodName number', hintText: '01712345678'),
        validator: (value) => isMobileNumber(value) ? null : 'Enter the 11 digit number you sent from',
      ),
      const SizedBox(height: 12),
      TextFormField(
        controller: widget.details.transaction,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(labelText: 'Transaction ID', hintText: '8N7A6D5EKL'),
        validator: (value) => RegExp(r'^[A-Za-z0-9]{6,20}$').hasMatch((value ?? '').replaceAll(' ', ''))
            ? null
            : 'Enter the ID exactly as your app shows it',
      ),
    ]);
  }
}
