import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import '../widgets/medicines.dart';
import 'account_screen.dart';
import 'cart_screen.dart';
import 'order_screen.dart';
import 'prescription_screen.dart';

/// Where medicine orders start: a prescription photo, the cart, and orders already placed.
class MedicinesScreen extends StatefulWidget {
  const MedicinesScreen({super.key, required this.onOpenRecords, this.picker});

  final VoidCallback onOpenRecords;

  /// Replaced in tests
  final ImagePicker? picker;

  @override
  State<MedicinesScreen> createState() => _MedicinesScreenState();
}

class _MedicinesScreenState extends State<MedicinesScreen> {
  bool _reading = false;
  int _inCart = 0;
  List<MedicineOrder>? _orders;
  String? _ordersError;

  @override
  void initState() {
    super.initState();
    medicinesChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    medicinesChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    await Future.wait([_loadCart(), _loadOrders()]);
  }

  Future<void> _loadCart() async {
    try {
      final cart = await Api.instance.cart();
      if (mounted) setState(() => _inCart = cart.items.length);
    } on ApiError {
      // The count is a hint; the cart screen says what went wrong
    }
  }

  Future<void> _loadOrders() async {
    try {
      final orders = await Api.instance.myOrders();
      if (mounted) {
        setState(() {
          _orders = orders;
          _ordersError = null;
        });
      }
    } on ApiError catch (error) {
      if (mounted) setState(() => _ordersError = error.message);
    }
  }

  Future<void> _open(Widget screen) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => screen));
    if (mounted) await _load();
  }

  Future<void> _repeat(MedicineOrder order) async {
    try {
      await Api.instance.repeatOrder(order.id);
      if (mounted) await _open(const CartScreen());
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  Future<void> _send(ImageSource source) async {
    final XFile? photo;
    try {
      // The reader needs no more than this, and a smaller photo sends faster
      photo = await (widget.picker ?? ImagePicker())
          .pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 88);
    } on Exception {
      if (mounted) {
        showMessage(context, "Couldn't open the photo. Check that Chikitsync may use your camera and photos.");
      }
      return;
    }
    if (photo == null || !mounted) return;
    setState(() => _reading = true);
    PrescriptionRead? read;
    try {
      read = await Api.instance.uploadPrescription(bytes: await photo.readAsBytes(), fileName: photo.name);
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    }
    if (!mounted) return;
    setState(() => _reading = false);
    if (read != null) await _open(PrescriptionScreen.photo(read));
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Wordmark(), actions: [
          IconButton(
            tooltip: 'Cart',
            onPressed: () => _open(const CartScreen()),
            icon: Badge(
              isLabelVisible: _inCart > 0,
              label: Text('$_inCart'),
              child: const Icon(Icons.shopping_cart_outlined),
            ),
          ),
          const AccountButton(),
        ]),
        body: RefreshIndicator(
          onRefresh: _load,
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
            for (final order in (_orders ?? <MedicineOrder>[]).where((order) => order.repeatDue).take(1))
              Panel(title: 'Time to buy your monthly medicines', children: [
                Text('Order ${order.number} was a month ago. Put the same medicines in your cart and check them '
                    'before you order.'),
                const SizedBox(height: 8),
                FilledButton(onPressed: () => _repeat(order), child: const Text('Buy again')),
              ]),
            Masthead(
              title: 'Order from a prescription',
              body: 'Lay the page flat in good light and fit all of it in the photo. AI reads the medicines on our own '
                  'computer, then you check each one.',
              art: const Sewn(Picture.capsule),
              child: _reading
                  ? const Row(children: [
                      SizedBox.square(
                        dimension: 24,
                        child: CircularProgressIndicator(strokeWidth: 3, color: Palette.action),
                      ),
                      SizedBox(width: 12),
                      Expanded(child: Text('Reading your prescription. This takes about 20 seconds.')),
                    ])
                  : Wrap(spacing: 8, runSpacing: 8, children: [
                      FilledButton.icon(
                        key: const Key('prescription-camera'),
                        onPressed: () => _send(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: const Text('Take a photo'),
                      ),
                      OutlinedButton.icon(
                        key: const Key('prescription-gallery'),
                        style: onClothButton,
                        onPressed: () => _send(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: const Text('From gallery'),
                      ),
                    ]),
            ),
            const SizedBox(height: 12),
            Card(
              child: ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('Sent by a Chikitsync doctor?'),
                subtitle: const Text('Open it in your records and order from there.'),
                trailing: const Icon(Icons.chevron_right),
                onTap: widget.onOpenRecords,
              ),
            ),
            const SectionTitle('Your orders'),
            ..._orderList(),
            const DemoNotice(),
          ]),
        ),
      );

  List<Widget> _orderList() {
    final orders = _orders;
    if (orders == null) {
      return [
        if (_ordersError != null)
          ErrorView(message: _ordersError!, onRetry: _loadOrders)
        else
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator())),
      ];
    }
    if (orders.isEmpty) {
      return const [
        EmptyView(
          art: Sewn(Picture.parcel),
          title: 'No orders yet',
          body: 'Orders you place will appear here, with where they are.',
        ),
      ];
    }
    return [
      for (final order in orders)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: OrderCard(order: order, onTap: () => _open(OrderScreen(orderId: order.id))),
        ),
    ];
  }
}
