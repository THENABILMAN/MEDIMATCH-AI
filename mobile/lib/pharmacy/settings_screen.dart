import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// The shop's details. Patients see these when they order.
class PharmacySettingsScreen extends StatelessWidget {
  const PharmacySettingsScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Your pharmacy')),
        body: Loader<Pharmacy>(
          load: Api.instance.myPharmacy,
          builder: (context, pharmacy, _) => _SettingsForm(pharmacy: pharmacy),
        ),
      );
}

class _SettingsForm extends StatefulWidget {
  const _SettingsForm({required this.pharmacy});

  final Pharmacy pharmacy;

  @override
  State<_SettingsForm> createState() => _SettingsFormState();
}

class _SettingsFormState extends State<_SettingsForm> {
  final _form = GlobalKey<FormState>();
  late bool _isOpen = widget.pharmacy.isOpen;
  late final _fee = TextEditingController(text: '${widget.pharmacy.deliveryFee}');
  late final _feeOutside = TextEditingController(text: '${widget.pharmacy.deliveryFeeOutside}');
  late final _address = TextEditingController(text: widget.pharmacy.address ?? '');
  late final _phone = TextEditingController(text: widget.pharmacy.phone ?? '');
  late final _payTo = TextEditingController(text: widget.pharmacy.paymentNumber ?? '');
  bool _busy = false;

  @override
  void dispose() {
    for (final field in [_fee, _feeOutside, _address, _phone, _payTo]) {
      field.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      await Api.instance.savePharmacy(
        isOpen: _isOpen,
        deliveryFee: int.parse(_fee.text.trim()),
        deliveryFeeOutside: int.parse(_feeOutside.text.trim()),
        address: _address.text.trim(),
        phone: _phone.text.trim(),
        paymentNumber: _payTo.text.trim(),
      );
      if (mounted) showMessage(context, 'Saved');
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Form(
        key: _form,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(widget.pharmacy.name,
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            SwitchListTile(
              value: _isOpen,
              onChanged: (isOpen) => setState(() => _isOpen = isOpen),
              title: const Text('Taking orders'),
              subtitle: const Text('Turn this off when you are closed. Orders already sent stay.'),
              contentPadding: EdgeInsets.zero,
            ),
            const SizedBox(height: 12),
            _feeField('delivery-fee', 'Delivery inside Dhaka City, in taka', _fee),
            const SizedBox(height: 12),
            _feeField('delivery-fee-outside', 'Delivery outside Dhaka City, in taka', _feeOutside),
            const SizedBox(height: 12),
            TextFormField(
              controller: _address,
              maxLength: 300,
              decoration: const InputDecoration(labelText: 'Address (optional)', counterText: ''),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _phone,
              maxLength: 30,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(labelText: 'Phone (optional)', counterText: ''),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _payTo,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'bKash and Nagad number (optional)',
                helperText: 'Leave this empty to take cash on delivery only.',
                errorMaxLines: 2,
              ),
              validator: (value) => (value ?? '').trim().isEmpty || isMobileNumber(value)
                  ? null
                  : 'Enter an 11 digit mobile number, such as 01712345678.',
            ),
            const SizedBox(height: 20),
            FilledButton(onPressed: _busy ? null : _save, child: Text(_busy ? 'Saving…' : 'Save')),
            const SizedBox(height: 12),
            const Text('Add and remove coupons on the website.', style: TextStyle(color: Palette.muted)),
          ]),
        ),
      );

  Widget _feeField(String key, String label, TextEditingController controller) => TextFormField(
        key: Key(key),
        controller: controller,
        keyboardType: TextInputType.number,
        decoration: InputDecoration(labelText: label),
        validator: (value) {
          final text = (value ?? '').trim();
          return RegExp(r'^\d{1,4}$').hasMatch(text) && int.parse(text) <= 5000
              ? null
              : 'Enter a whole number from 0 to 5000.';
        },
      );
}
