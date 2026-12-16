import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/medicines.dart';
import '../widgets/pay_fields.dart';
import '../widgets/places.dart';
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
  final _area = TextEditingController();
  final _address = TextEditingController();
  final _note = TextEditingController();
  final _coupon = TextEditingController();
  final _payment = PayDetails();
  late Cart _cart = widget.cart;
  List<DeliveryRegion>? _regions;
  String _region = '';
  String _district = '';
  CouponOffer? _offer;
  String? _couponProblem;
  bool _checking = false;
  bool _monthly = false;
  bool _payNow = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _fillIn();
  }

  @override
  void dispose() {
    for (final field in [_name, _phone, _area, _address, _note, _coupon]) {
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

  int get _off => _offer?.off(_cart.subtotal) ?? 0;
  int? get _delivery => _cart.pharmacy?.feeTo(_region);
  int get _total => _cart.subtotal - _off + (_delivery ?? 0);

  Map<String, List<String>> get _districts =>
      _regions?.where((region) => region.name == _region).firstOrNull?.districts ?? const {};
  List<String> get _areas => _districts[_district] ?? const [];

  Future<List<String>?> _regionNames() async {
    try {
      _regions ??= await Api.instance.deliveryAreas();
      return [for (final region in _regions!) region.name];
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
      return null;
    }
  }

  Future<List<String>?> _districtNames() async {
    if (_region.isEmpty) {
      showMessage(context, 'Choose a region first.');
      return null;
    }
    return _districts.keys.toList();
  }

  void _chooseRegion(String region) => setState(() {
        _region = region;
        // Dhaka City has only one, so it is chosen already
        _district = _districts.length == 1 ? _districts.keys.single : '';
        _area.clear();
      });

  Future<void> _applyCoupon() async {
    final code = _coupon.text.trim();
    if (!RegExp(r'^[A-Za-z0-9]{3,20}$').hasMatch(code)) {
      setState(() => _couponProblem = 'Enter the code as it was given to you.');
      return;
    }
    setState(() => _checking = true);
    try {
      final offer = await Api.instance.checkCoupon(code);
      if (!mounted) return;
      _coupon.clear();
      setState(() {
        _offer = offer;
        _couponProblem = null;
      });
    } on ApiError catch (error) {
      if (mounted) setState(() => _couponProblem = error.message);
    } finally {
      if (mounted) setState(() => _checking = false);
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
        region: _region,
        district: _district,
        area: _area.text.trim(),
        address: _address.text.trim(),
        note: _note.text.trim(),
        monthly: _monthly,
        couponCode: _off > 0 ? _offer?.code : null,
        expectedTotal: _total,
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
    final total = formatPrice(_total);
    return Scaffold(
      appBar: AppBar(title: const Text('Checkout')),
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
            PlaceField(
              label: 'Region',
              value: _region,
              options: _regionNames,
              onChanged: _chooseRegion,
              error: 'Choose a region.',
            ),
            const SizedBox(height: 12),
            PlaceField(
              label: 'City or district',
              value: _district,
              options: _districtNames,
              onChanged: (district) => setState(() {
                _district = district;
                _area.clear();
              }),
              error: 'Choose a city or district.',
            ),
            const SizedBox(height: 12),
            if (_areas.isEmpty)
              TextFormField(
                controller: _area,
                maxLength: 100,
                decoration: const InputDecoration(labelText: 'Area (optional)', counterText: ''),
              )
            else
              PlaceField(
                label: 'Area (optional)',
                value: _area.text,
                options: () async => _areas,
                onChanged: (area) => setState(() => _area.text = area),
              ),
            const SizedBox(height: 12),
            TextFormField(
              key: const Key('order-address'),
              controller: _address,
              minLines: 2,
              maxLines: 4,
              maxLength: 300,
              decoration: const InputDecoration(
                labelText: 'Address',
                helperText: 'House, road and anything that helps find you.',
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
            if (_payNow && payTo != null)
              // The amount to send is not known until the region is
              if (_delivery == null)
                const Text('Choose a region first, so you know how much to send.')
              else
                PayFields(details: _payment, amount: total, payTo: payTo),
            const SizedBox(height: 16),
            Panel(title: 'Have a coupon?', children: [_couponBox()]),
            Card(
              clipBehavior: Clip.antiAlias,
              child: CheckboxListTile(
                value: _monthly,
                onChanged: (monthly) => setState(() => _monthly = monthly ?? false),
                controlAffinity: ListTileControlAffinity.leading,
                title: const Text('I want to buy these every month'),
                subtitle: const Text('We remind you here after 30 days. Nothing is ordered without you.'),
              ),
            ),
            const SizedBox(height: 12),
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
              Totals(subtotal: _cart.subtotal, discount: _off, delivery: _delivery, total: _total),
            ]),
            FilledButton(
              onPressed: _busy ? null : _order,
              child: Text(_busy ? 'Sending…' : _delivery == null ? 'Place order' : 'Place order, $total'),
            ),
            const DemoNotice(),
          ]),
        ),
      ),
    );
  }

  Widget _couponBox() {
    final offer = _offer;
    if (offer == null) {
      return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: TextField(
            key: const Key('coupon'),
            controller: _coupon,
            maxLength: 20,
            textCapitalization: TextCapitalization.characters,
            decoration: InputDecoration(
              labelText: 'Coupon code',
              errorText: _couponProblem,
              errorMaxLines: 3,
              counterText: '',
            ),
          ),
        ),
        const SizedBox(width: 8),
        OutlinedButton(onPressed: _checking ? null : _applyCoupon, child: const Text('Apply')),
      ]);
    }
    return Row(children: [
      Expanded(
        child: Text(
          _off > 0
              ? '${offer.code} takes ${offer.percentOff}% off your medicines.'
              : 'This coupon needs medicines worth at least ${formatPrice(offer.minSubtotal)}.',
          style: const TextStyle(color: Palette.muted),
        ),
      ),
      TextButton(onPressed: () => setState(() => _offer = null), child: const Text('Remove')),
    ]);
  }
}
