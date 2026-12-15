import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import 'common.dart';

/// Goes up when the cart or an order changes, so the Medicines tab can refresh.
final medicinesChanged = ValueNotifier<int>(0);

const maxQuantity = 500;

/// A product's name, what is in it, and its price for one.
class MedicineLabel extends StatelessWidget {
  const MedicineLabel(this.medicine, {super.key});

  final PharmacyMedicine medicine;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
          Text(medicine.title, style: const TextStyle(fontWeight: FontWeight.w700)),
          if (!medicine.inStock) const Tag('Out of stock', color: Palette.warning, background: Palette.warningTint),
        ]),
        Text(medicine.detail, style: const TextStyle(color: Palette.muted, fontSize: 13)),
        Text('${formatPrice(medicine.price)} each', style: const TextStyle(fontSize: 13)),
      ]);
}

/// Buttons for small changes and a box for a whole course. Typing counts once the box is left.
class QuantityPicker extends StatefulWidget {
  const QuantityPicker({super.key, required this.name, required this.value, required this.onChanged});

  final String name;
  final int value;
  final ValueChanged<int> onChanged;

  @override
  State<QuantityPicker> createState() => _QuantityPickerState();
}

class _QuantityPickerState extends State<QuantityPicker> {
  late final _text = TextEditingController(text: '${widget.value}');
  late final _focus = FocusNode()..addListener(_onFocus);

  @override
  void didUpdateWidget(QuantityPicker old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus) _text.text = '${widget.value}';
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _onFocus() {
    if (!_focus.hasFocus) _commit(int.tryParse(_text.text) ?? widget.value);
  }

  void _commit(int next) {
    final safe = next.clamp(1, maxQuantity);
    _text.text = '$safe';
    if (safe != widget.value) widget.onChanged(safe);
  }

  /// A number typed just before pressing a button is the one to change.
  int get _current => int.tryParse(_text.text) ?? widget.value;

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton.outlined(
          tooltip: 'One fewer ${widget.name}',
          onPressed: widget.value <= 1 ? null : () => _commit(_current - 1),
          icon: const Icon(Icons.remove),
        ),
        SizedBox(
          width: 64,
          child: Semantics(
            label: 'Quantity of ${widget.name}',
            child: TextField(
              controller: _text,
              focusNode: _focus,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              maxLength: 3,
              decoration: const InputDecoration(
                counterText: '',
                isDense: true,
                contentPadding: EdgeInsets.symmetric(horizontal: 4, vertical: 12),
              ),
              onSubmitted: (_) => _focus.unfocus(),
            ),
          ),
        ),
        IconButton.outlined(
          tooltip: 'One more ${widget.name}',
          onPressed: widget.value >= maxQuantity ? null : () => _commit(_current + 1),
          icon: const Icon(Icons.add),
        ),
      ]);
}

/// Finds a medicine by brand or generic name.
class MedicineSearch extends StatefulWidget {
  const MedicineSearch({super.key, required this.onAdd});

  final Future<void> Function(PharmacyMedicine medicine) onAdd;

  @override
  State<MedicineSearch> createState() => _MedicineSearchState();
}

class _MedicineSearchState extends State<MedicineSearch> {
  Timer? _wait;
  int _asked = 0;
  bool _loading = false;
  bool _adding = false;
  List<PharmacyMedicine>? _found;
  String? _error;

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  void _onText(String text) {
    _wait?.cancel();
    final search = text.trim();
    final asked = ++_asked;
    setState(() {
      _error = null;
      _loading = search.length >= 2;
      if (!_loading) _found = null;
    });
    if (_loading) _wait = Timer(const Duration(milliseconds: 300), () => _search(search, asked));
  }

  Future<void> _search(String search, int asked) async {
    List<PharmacyMedicine>? found;
    String? problem;
    try {
      found = await Api.instance.searchMedicines(search);
    } on ApiError catch (error) {
      problem = error.message;
    }
    // Only the latest search counts
    if (!mounted || asked != _asked) return;
    setState(() {
      _found = found;
      _error = problem;
      _loading = false;
    });
  }

  Future<void> _add(PharmacyMedicine medicine) async {
    setState(() => _adding = true);
    await widget.onAdd(medicine);
    if (mounted) setState(() => _adding = false);
  }

  @override
  Widget build(BuildContext context) {
    final found = _found;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        key: const Key('medicine-search'),
        onChanged: _onText,
        decoration: const InputDecoration(
          labelText: 'Search medicines',
          helperText: 'By brand or generic name',
          prefixIcon: Icon(Icons.search),
        ),
      ),
      if (_loading)
        const Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator()))
      else if (_error != null)
        Padding(padding: const EdgeInsets.only(top: 12), child: Text(_error!))
      else if (found != null && found.isEmpty)
        const Padding(padding: EdgeInsets.only(top: 12), child: Text('No medicine found with that name.'))
      else if (found != null)
        for (final medicine in found)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Row(children: [
              Expanded(child: MedicineLabel(medicine)),
              const SizedBox(width: 8),
              OutlinedButton(
                onPressed: medicine.inStock && !_adding ? () => _add(medicine) : null,
                child: Text('Add', semanticsLabel: 'Add ${medicine.title} to cart'),
              ),
            ]),
          ),
    ]);
  }
}

/// The photo of a prescription. Tapping opens it full screen, where it can be zoomed.
class PrescriptionPhoto extends StatelessWidget {
  const PrescriptionPhoto({super.key, required this.id});

  final String id;

  @override
  Widget build(BuildContext context) => SizedBox(
        height: 280,
        child: Loader<String>(
          load: () => Api.instance.prescriptionUrl(id),
          builder: (context, url, _) => Semantics(
            button: true,
            label: 'Open the prescription full size',
            child: InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => Scaffold(
                    appBar: AppBar(title: const Text('Prescription')),
                    body: InteractiveViewer(maxScale: 6, child: Center(child: _image(url))),
                  ),
                ),
              ),
              child: Center(child: _image(url)),
            ),
          ),
        ),
      );

  Widget _image(String url) => Image.network(
        url,
        fit: BoxFit.contain,
        errorBuilder: (_, _, _) => const Text('The photo could not be opened.'),
      );
}

/// One order in a list, for the patient and the pharmacy.
class OrderCard extends StatelessWidget {
  const OrderCard({super.key, required this.order, required this.onTap, this.showName = false});

  final MedicineOrder order;
  final VoidCallback onTap;
  final bool showName;

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
          title: Wrap(spacing: 8, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Order ${order.number}', style: const TextStyle(fontWeight: FontWeight.w700)),
            Tag.order(order.status),
          ]),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 4),
            Text(
              showName ? order.recipientName : order.items.map((item) => item.title).join(', '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              [
                formatDateTime(order.placedAt),
                '${order.items.length} ${order.items.length == 1 ? 'medicine' : 'medicines'}',
                formatPrice(order.total),
              ].join(' · '),
              style: const TextStyle(color: Palette.muted),
            ),
          ]),
          trailing: const Icon(Icons.chevron_right),
          onTap: onTap,
        ),
      );
}

/// The order's number and status, at the top of its screen.
class OrderHeading extends StatelessWidget {
  const OrderHeading(this.order, {super.key});

  final MedicineOrder order;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 0, 4, 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Wrap(spacing: 12, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Order ${order.number}',
                style: Theme.of(context).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w800)),
            Tag.order(order.status),
          ]),
          Text(order.pharmacy.name, style: const TextStyle(color: Palette.muted)),
        ]),
      );
}

/// The order's steps, ticked as the pharmacy moves it on.
class OrderProgress extends StatelessWidget {
  const OrderProgress(this.order, {super.key});

  final MedicineOrder order;

  @override
  Widget build(BuildContext context) {
    final steps = [
      ('Order sent', order.placedAt),
      ('Prescription checked and accepted', order.acceptedAt),
      ('Medicines packed', order.packedAt),
      ('On the way', order.sentAt),
      ('Delivered', order.status == 'delivered' ? order.closedAt : null),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final (label, time) in steps)
        // A stopped order has no steps left to wait for
        if (time != null || !order.isStopped)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(time == null ? Icons.radio_button_unchecked : Icons.check_circle,
                  color: time == null ? Palette.muted : Palette.primary),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(label,
                      style: time == null
                          ? const TextStyle(color: Palette.muted)
                          : const TextStyle(fontWeight: FontWeight.w600)),
                  if (time != null) Text(formatDateTime(time), style: const TextStyle(color: Palette.muted, fontSize: 13)),
                ]),
              ),
            ]),
          ),
      if (order.isStopped) ...[
        Text(
          [
            order.status == 'rejected' ? 'Turned down' : 'Cancelled',
            if (order.closedAt != null) formatDateTime(order.closedAt!),
          ].join(' · '),
          style: const TextStyle(fontWeight: FontWeight.w700),
        ),
        if ((order.closedReason ?? '').isNotEmpty) Text('Reason: ${order.closedReason}'),
      ],
    ]);
  }
}

/// What was ordered and what it costs.
class OrderItems extends StatelessWidget {
  const OrderItems(this.order, {super.key, this.flagUnprescribed = false});

  final MedicineOrder order;

  /// The pharmacist needs to see what no prescription asked for
  final bool flagUnprescribed;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (final item in order.items) ...[
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(item.title, style: const TextStyle(fontWeight: FontWeight.w700)),
                Text(item.detail, style: const TextStyle(color: Palette.muted, fontSize: 13)),
                if (flagUnprescribed && !item.prescribed)
                  const Padding(
                    padding: EdgeInsets.only(top: 4),
                    child: Tag('Added by the patient', color: Palette.warning, background: Palette.warningTint),
                  ),
              ]),
            ),
            const SizedBox(width: 12),
            Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text('× ${item.quantity}', style: const TextStyle(fontWeight: FontWeight.w700)),
              Text(formatPrice(item.unitPrice * item.quantity)),
            ]),
          ]),
          const Divider(height: 20),
        ],
        Totals(subtotal: order.subtotal, delivery: order.deliveryFee, total: order.total),
      ]);
}

class Totals extends StatelessWidget {
  const Totals({super.key, required this.subtotal, required this.delivery, required this.total});

  final int subtotal;
  final int delivery;
  final int total;

  @override
  Widget build(BuildContext context) {
    Widget line(String label, int amount, [TextStyle? style]) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
            Text(label, style: style ?? const TextStyle(color: Palette.muted)),
            Text(formatPrice(amount), style: style),
          ]),
        );
    return Column(children: [
      line('Medicines', subtotal),
      line('Home delivery', delivery),
      line('Total', total, const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
    ]);
  }
}

const methodNames = {'cash': 'Cash on delivery', 'bkash': 'bKash', 'nagad': 'Nagad'};

/// How the payment stands, in the patient's words.
String paymentText(MedicineOrder order) {
  final amount = formatPrice(order.total);
  return switch (order.paymentStatus) {
    'on_delivery' => 'Pay $amount when it arrives',
    'checking' => 'The pharmacy is checking your payment',
    'paid' => '$amount paid',
    'not_paid' => 'Nothing to pay',
    'refund_due' => '$amount will be sent back to you',
    'refunded' => '$amount sent back, ID ${order.refundTransactionId ?? ''}',
    final other => other,
  };
}

class DemoNotice extends StatelessWidget {
  const DemoNotice({super.key});

  @override
  Widget build(BuildContext context) => const Padding(
        padding: EdgeInsets.fromLTRB(4, 12, 4, 12),
        child: Text(
          'This is a university project. Orders are handled inside MediMatch and are not connected to the real '
          'Lazz Pharma shop.',
          style: TextStyle(color: Palette.muted, fontSize: 13),
        ),
      );
}
