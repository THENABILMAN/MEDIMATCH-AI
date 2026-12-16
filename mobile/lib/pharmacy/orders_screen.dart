import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import '../widgets/medicines.dart';
import 'order_screen.dart';

const _views = {
  'new': ('New', 'No new orders', 'A new order will appear here as soon as a patient sends it.'),
  'active': ('Preparing', 'Nothing to prepare', 'Orders you accept stay here until they are delivered.'),
  'refunds': ('Refunds', 'No refunds to send', 'When a paid order is cancelled, the money to send back is listed here.'),
  'done': ('Finished', 'No finished orders', 'Delivered, turned down and cancelled orders are kept here.'),
};

/// Orders sent to the pharmacy. New ones appear on their own.
class PharmacyOrdersScreen extends StatefulWidget {
  const PharmacyOrdersScreen({super.key, required this.onChanged});

  /// Called after an order is opened, so the waiting count can refresh
  final VoidCallback onChanged;

  @override
  State<PharmacyOrdersScreen> createState() => _PharmacyOrdersScreenState();
}

class _PharmacyOrdersScreenState extends State<PharmacyOrdersScreen> {
  String _view = 'new';

  @override
  Widget build(BuildContext context) {
    final (_, emptyTitle, emptyBody) = _views[_view]!;
    return Scaffold(
      appBar: AppBar(title: const Text('Orders')),
      body: Column(children: [
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(spacing: 8, children: [
            for (final MapEntry(key: view, value: (label, _, _)) in _views.entries)
              ChoiceChip(
                label: Text(label),
                showCheckmark: false,
                selected: view == _view,
                onSelected: (_) => setState(() => _view = view),
              ),
          ]),
        ),
        Expanded(
          child: Live<List<MedicineOrder>>(
            key: ValueKey(_view),
            load: () => Api.instance.pharmacyOrders(_view),
            builder: (context, orders, reload) => RefreshIndicator(
              onRefresh: reload,
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 24), children: [
                if (orders.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 80),
                    child: EmptyView(art: const Sewn(Picture.parcel), title: emptyTitle, body: emptyBody),
                  ),
                for (final order in orders)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: OrderCard(
                      order: order,
                      showName: true,
                      onTap: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => PharmacyOrderScreen(orderId: order.id)),
                        );
                        widget.onChanged();
                        await reload();
                      },
                    ),
                  ),
              ]),
            ),
          ),
        ),
      ]),
    );
  }
}
