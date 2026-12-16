import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import '../widgets/medicines.dart';
import 'checkout_screen.dart';

/// The patient changes quantities and brands, adds and removes, then goes on to delivery.
class CartScreen extends StatefulWidget {
  const CartScreen({super.key});

  @override
  State<CartScreen> createState() => _CartScreenState();
}

class _CartScreenState extends State<CartScreen> {
  Cart? _cart;
  String? _error;

  /// Quantities pressed but not yet answered by the server
  final _wanted = <String, int>{};
  Future<void> _queue = Future.value();
  int _waiting = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    medicinesChanged.value++;
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final cart = await Api.instance.cart();
      if (mounted) {
        setState(() {
          _cart = cart;
          _error = null;
        });
      }
    } on ApiError catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  /// Changes go out one at a time and only the last answer is shown, so quick presses are never undone.
  /// Returns whether the change was saved.
  Future<bool> _change(Future<Cart> Function() send) {
    setState(() => _waiting++);
    final done = _queue.then((_) => _sendChange(send));
    _queue = done;
    return done;
  }

  Future<bool> _sendChange(Future<Cart> Function() send) async {
    Cart? cart;
    try {
      cart = await send();
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    }
    _waiting--;
    // Closed before this was saved, so the tab's count was read too early
    if (!mounted) medicinesChanged.value++;
    if (mounted && _waiting == 0) {
      setState(() {
        _wanted.clear();
        _cart = cart ?? _cart;
      });
      if (cart == null) await _load();
    }
    return cart != null;
  }

  Future<void> _add(PharmacyMedicine medicine) async {
    final added = await _change(() => Api.instance.addToCart({medicine.id: 1}));
    if (added && mounted) showMessage(context, '${medicine.title} is in your cart');
  }

  Future<void> _otherBrands(PharmacyMedicine medicine) async {
    final other = await showModalBottomSheet<PharmacyMedicine>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _OtherBrands(medicine: medicine),
    );
    if (other == null || !mounted) return;
    final changed = await _change(() => Api.instance.swapBrand(medicine.id, other.id));
    if (changed && mounted) showMessage(context, 'Changed to ${other.title}');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Your cart')),
        body: _body(),
      );

  Widget _body() {
    final cart = _cart;
    if (cart == null) {
      return _error == null
          ? const Center(child: CircularProgressIndicator())
          : ErrorView(message: _error!, onRetry: _load);
    }
    final pharmacy = cart.pharmacy;
    if (pharmacy == null || cart.items.isEmpty) {
      return EmptyView(
        art: const Sewn(Picture.capsule),
        title: 'Your cart is empty',
        body: 'Add a prescription photo and its medicines will be ready for you to check.',
        action: FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Go back')),
      );
    }
    final problem = !pharmacy.isOpen
        ? '${pharmacy.name} is not taking orders right now.'
        : cart.items.any((item) => !item.medicine.inStock)
            ? 'Remove medicines that are out of stock, or choose another brand.'
            : !cart.hasPrescription
                ? 'Add a prescription before you order. The pharmacy checks it.'
                : null;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
          child: Text('From ${pharmacy.name}. Change anything before you order.',
              style: const TextStyle(color: Palette.muted)),
        ),
        for (final item in cart.items) _item(item),
        Panel(title: 'Add another medicine', children: [MedicineSearch(onAdd: _add)]),
        Panel(title: 'Your order', receipt: true, children: [
          // Faded while a change is on its way, because the total is about to move
          Opacity(
            opacity: _waiting > 0 ? 0.4 : 1,
            child: Row(mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
              const Text('Medicines'),
              Text(formatPrice(cart.subtotal), style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
            ]),
          ),
          const Text('Delivery is added once you say where.', style: TextStyle(color: Palette.muted, fontSize: 13)),
        ]),
        if (problem != null) WarningBox(problem),
        FilledButton(
          onPressed: problem != null || _waiting > 0
              ? null
              : () async {
                  await Navigator.push(context, MaterialPageRoute(builder: (_) => CheckoutScreen(cart: cart)));
                  if (mounted) await _load();
                },
          child: const Text('Continue to delivery'),
        ),
      ]),
    );
  }

  Widget _item(CartItem item) {
    final medicine = item.medicine;
    final quantity = _wanted[medicine.id] ?? item.quantity;
    return Panel(key: ValueKey(medicine.id), children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(child: MedicineLabel(medicine)),
        const SizedBox(width: 12),
        Text(
          formatPrice(_wanted.containsKey(medicine.id) ? medicine.price * quantity : item.lineTotal),
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
      ]),
      const SizedBox(height: 12),
      Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        QuantityPicker(
          name: medicine.title,
          value: quantity,
          onChanged: (next) {
            _wanted[medicine.id] = next;
            _change(() => Api.instance.setQuantity(medicine.id, next));
          },
        ),
        TextButton(
          onPressed: _waiting > 0 ? null : () => _otherBrands(medicine),
          child: Text('Other brands', semanticsLabel: 'Other brands of ${medicine.title}'),
        ),
        IconButton(
          tooltip: 'Remove ${medicine.title}',
          onPressed: _waiting > 0 ? null : () => _change(() => Api.instance.removeFromCart(medicine.id)),
          icon: const Icon(Icons.delete_outline),
        ),
      ]),
    ]);
  }
}

/// Brands with the same generic, strength and form. The patient picks; nothing is suggested.
class _OtherBrands extends StatelessWidget {
  const _OtherBrands({required this.medicine});

  final PharmacyMedicine medicine;

  @override
  Widget build(BuildContext context) => SafeArea(
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.7,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 24, 16, 0),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text('Other brands of ${medicine.title}',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              const Text(
                'These have the same generic, strength and form. Ask your doctor or the pharmacist before you change '
                'a brand.',
                style: TextStyle(color: Palette.muted),
              ),
              const SizedBox(height: 8),
              Expanded(
                child: Loader<List<PharmacyMedicine>>(
                  load: () => Api.instance.otherBrands(medicine.id),
                  builder: (context, others, _) => others.isEmpty
                      ? const EmptyView(
                          art: Sewn(Picture.capsule),
                          title: 'No other brand',
                          body: 'Nothing with the same generic, strength and form is in stock.',
                        )
                      : ListView.separated(
                          itemCount: others.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, index) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(children: [
                              Expanded(child: MedicineLabel(others[index])),
                              const SizedBox(width: 8),
                              OutlinedButton(
                                onPressed: () => Navigator.pop(context, others[index]),
                                child: Text('Use this', semanticsLabel: 'Use ${others[index].title} instead'),
                              ),
                            ]),
                          ),
                        ),
                ),
              ),
            ]),
          ),
        ),
      );
}
