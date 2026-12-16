import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../widgets/common.dart';
import '../widgets/medicines.dart';
import '../widgets/pay_fields.dart';
import 'order_screen.dart';

/// Where the medicines go and how they are paid for.
class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.cart});

  final Cart cart;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _note = TextEditingController();
  final _payment = PayDetails();
  late Cart _cart = widget.cart;
  bool _payNow = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _fillIn();
  }

  @override
  void dispose() {
    for (final field in [_name, _phone, _address, _note]) {
      field.dispose();
    }
    _payment.dispose();
    super.dispose();
  }

  Future<void> _fillIn() async {
    try {
      final me = await Api.instance.me();
      if (!mounted) return;
      if (_name.text.isEmpty) _name.text = me.fullName;
      if (_phone.text.isEmpty) _phone.text = me.phone ?? '';
    } on ApiError {
      // The patient can type them
    }
  }

  Future<void> _order() async {
    if (!_form.currentState!.validate()) {
      showMessage(context, 'Check the details marked in red.');
      return;
    }
    setState(() => _busy = true);
    try {
      final order = await Api.instance.placeOrder(
        name: _name.text.trim(),
        phone: _phone.text.trim(),
        address: _address.text.trim(),
        note: _note.text.trim(),
        expectedTotal: _cart.total,
        payment: _payNow && _cart.pharmacy?.paymentNumber != null
            ? (
                method: _payment.method,
                senderNumber: _payment.sender.text.replaceAll(RegExp(r'[\s-]'), ''),
                transactionId: _payment.transaction.text.replaceAll(' ', '').toUpperCase(),
              )
            : null,
      );
      medicinesChanged.value++;
      if (!mounted) return;
      showMessage(context, 'Order sent to ${order.pharmacy.name}');
      // The cart and the prescription are finished with, so Back goes to the app's tabs
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute<void>(builder: (_) => OrderScreen(orderId: order.id)),
        (route) => route.isFirst,
      );
    } on ApiError catch (error) {
      if (!mounted) return;
      showMessage(context, error.message);
      // A price may have moved since the cart was opened. Show the new total before they try again
      if (error.status == 409) await _refreshCart();
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshCart() async {
    try {
      final cart = await Api.instance.cart();
      if (mounted) setState(() => _cart = cart);
    } on ApiError {
      // The message already says what is wrong
    }
  }

  @override
  Widget build(BuildContext context) {
    final payTo = _cart.pharmacy?.paymentNumber;
    final total = formatPrice(_cart.total);
    return Scaffold(
      appBar: AppBar(title: const Text('Delivery details')),
      body: Form(
        key: _form,
        // A column, so fields out of view are still built and checked
        child: SingleChildScrollView(
          // Room for the first field's label, which sits on its top edge
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextFormField(
              key: const Key('order-name'),
              controller: _name,
              maxLength: 100,
              decoration: const InputDecoration(labelText: 'Who will receive it', counterText: ''),
              validator: (value) => (value ?? '').trim().length < 2 ? 'Enter a name.' : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('order-phone'),
              controller: _phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Phone number',
                helperText: 'The delivery person will call this number.',
                errorMaxLines: 2,
              ),
              validator: (value) =>
                  isMobileNumber(value) ? null : 'Enter an 11 digit mobile number, such as 01712345678.',
            ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('order-address'),
              controller: _address,
              minLines: 2,
              maxLines: 4,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Full address',
                helperText: 'House, road, area and city.',
                errorMaxLines: 2,
                counterText: '',
              ),
              validator: (value) => (value ?? '').trim().length < 10
                  ? 'Enter the full address, so the delivery can find you.'
                  : null,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _note,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Note for the pharmacy (optional)', counterText: ''),
            ),
            const SectionTitle('How will you pay'),
            if (payTo == null)
              const Text('Cash on delivery. Pay when the medicines arrive.')
            else
              Card(
                clipBehavior: Clip.antiAlias,
                child: RadioGroup<bool>(
                  groupValue: _payNow,
                  onChanged: (now) => setState(() => _payNow = now ?? false),
                  child: const Column(children: [
                    RadioListTile<bool>(
                      value: false,
                      title: Text('Cash on delivery'),
                      subtitle: Text('Pay when the medicines arrive.'),
                    ),
                    RadioListTile<bool>(
                      value: true,
                      title: Text('bKash or Nagad'),
                      subtitle: Text('Send the money now and enter the transaction ID.'),
                    ),
                  ]),
                ),
              ),
            if (_payNow && payTo != null) PayFields(details: _payment, amount: total, payTo: payTo),
            const SizedBox(height: 16),
            Panel(title: 'Your order', receipt: true, children: [
              for (final item in _cart.items)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(children: [
                    Expanded(child: Text(item.medicine.title)),
                    Text('× ${item.quantity}'),
                  ]),
                ),
              const Divider(height: 20),
              Totals(subtotal: _cart.subtotal, delivery: _cart.deliveryFee, total: _cart.total),
            ]),
            FilledButton(
              onPressed: _busy ? null : _order,
              child: Text(_busy ? 'Sending…' : 'Place order, $total'),
            ),
            const DemoNotice(),
          ]),
        ),
      ),
    );
  }
}
