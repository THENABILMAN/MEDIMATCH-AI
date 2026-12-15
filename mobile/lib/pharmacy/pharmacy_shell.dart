import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../patient/account_screen.dart';
import 'orders_screen.dart';
import 'settings_screen.dart';
import 'stock_screen.dart';

/// The app for whoever runs the pharmacy: orders to fill, medicines and prices, and the shop's details.
class PharmacyShell extends StatefulWidget {
  const PharmacyShell({super.key});

  @override
  State<PharmacyShell> createState() => _PharmacyShellState();
}

class _PharmacyShellState extends State<PharmacyShell> {
  int _tab = 0;
  int _waiting = 0;
  late final Timer _timer;

  @override
  void initState() {
    super.initState();
    _refresh();
    _timer = Timer.periodic(const Duration(seconds: 15), (_) => _refresh());
  }

  @override
  void dispose() {
    _timer.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final waiting = await Api.instance.waitingOrders();
      if (mounted) setState(() => _waiting = waiting);
    } on ApiError {
      // The badge is a hint; the Orders tab shows the real list
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: _tab, children: [
          PharmacyOrdersScreen(onChanged: _refresh),
          const StockScreen(),
          const PharmacySettingsScreen(),
          const AccountScreen(),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (tab) => setState(() => _tab = tab),
          destinations: [
            NavigationDestination(
              icon: Badge(
                isLabelVisible: _waiting > 0,
                label: Text('$_waiting'),
                child: const Icon(Icons.receipt_long_outlined),
              ),
              label: 'Orders',
            ),
            const NavigationDestination(
              icon: Icon(Icons.medication_outlined),
              selectedIcon: Icon(Icons.medication),
              label: 'Medicines',
            ),
            const NavigationDestination(
              icon: Icon(Icons.storefront_outlined),
              selectedIcon: Icon(Icons.storefront),
              label: 'Pharmacy',
            ),
            const NavigationDestination(
              icon: Icon(Icons.person_outline),
              selectedIcon: Icon(Icons.person),
              label: 'Account',
            ),
          ],
        ),
      );
}
