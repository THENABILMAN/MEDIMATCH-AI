import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/medicines.dart';
import '../widgets/stages.dart';
import 'cart_screen.dart';

/// One order as the patient follows it. It refreshes on its own as the pharmacy moves it on.
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.orderId});

  final String orderId;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  @override
  void dispose() {
    // The order may have moved on while it was open, so the list behind it is out of date
    medicinesChanged.value++;
    super.dispose();
  }

  Future<void> _cancel(BuildContext context, MedicineOrder order, Future<void> Function() reload) async {
    final ok = await confirm(
      context,
      title: 'Cancel this order?',
      body: order.isCash
          ? 'The pharmacy will stop preparing it.'
          : 'The pharmacy will stop preparing it and send your money back.',
      action: 'Cancel order',
      danger: true,
    );
    if (!ok) return;
    try {
      await Api.instance.cancelOrder(order.id);
      if (context.mounted) showMessage(context, 'Order cancelled');
    } on ApiError catch (error) {
      if (context.mounted) showMessage(context, error.message);
    }
    await reload();
  }

  Future<void> _repeat(MedicineOrder order) async {
    try {
      await Api.instance.repeatOrder(order.id);
      if (mounted) await Navigator.push(context, MaterialPageRoute<void>(builder: (_) => const CartScreen()));
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    }
  }

  Future<void> _stopMonthly(MedicineOrder order, Future<void> Function() reload) async {
    try {
      await Api.instance.stopMonthly(order.id);
      if (mounted) showMessage(context, 'Monthly reminder stopped');
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    }
    await reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Your order')),
        body: Live<MedicineOrder>(
          load: () => Api.instance.order(widget.orderId),
          builder: (context, order, reload) => RefreshIndicator(
            onRefresh: reload,
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
              OrderHeading(order),
              OrderProgress(order),
              Panel(title: 'Medicines', receipt: true, children: [OrderItems(order)]),
              Panel(title: 'Deliver to', children: [
                Text(order.recipientName),
                Text(order.phone),
                Text(order.address),
                if ((order.note ?? '').isNotEmpty) Text(order.note!, style: const TextStyle(color: Palette.muted)),
              ]),
              Panel(title: 'Payment', children: [
                Text(paymentText(order)),
                Text([methodNames[order.paymentMethod], order.transactionId].nonNulls.join(' · '),
                    style: const TextStyle(color: Palette.muted)),
              ]),
              if (order.monthly)
                Panel(title: 'Every month', children: [
                  const Text('You buy these every month. We remind you here after 30 days.'),
                  TextButton(onPressed: () => _stopMonthly(order, reload), child: const Text('Stop reminding me')),
                ]),
              Wrap(spacing: 8, runSpacing: 8, children: [
                OutlinedButton.icon(
                  onPressed: () => _repeat(order),
                  icon: const Icon(Icons.replay),
                  label: const Text('Buy again'),
                ),
                if ((order.pharmacy.phone ?? '').isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => launchUrl(Uri(scheme: 'tel', path: order.pharmacy.phone)),
                    icon: const Icon(Icons.call_outlined),
                    label: const Text('Call the pharmacy'),
                  ),
                if (order.canCancel)
                  OutlinedButton(
                    onPressed: () => _cancel(context, order, reload),
                    child: const Text('Cancel order'),
                  ),
              ]),
            ]),
          ),
        ),
      );
}
