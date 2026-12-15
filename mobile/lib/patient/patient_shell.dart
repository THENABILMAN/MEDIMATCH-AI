import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../widgets/medicines.dart';
import 'appointments_screen.dart';
import 'chat_screen.dart';
import 'doctor_search_screen.dart';
import 'medicines_screen.dart';
import 'records_screen.dart';

class PatientShell extends StatefulWidget {
  const PatientShell({super.key});

  @override
  State<PatientShell> createState() => _PatientShellState();
}

class _PatientShellState extends State<PatientShell> {
  int _tab = 0;
  // Bumped after a booking, so the appointments tab reloads
  int _appointmentsVersion = 0;
  int _recordsVersion = 0;
  int _unread = 0;
  // Loaded on the first visit, so opening the app asks for less
  bool _medicinesOpened = false;

  @override
  void initState() {
    super.initState();
    _refreshUnread();
  }

  Future<void> _refreshUnread() async {
    try {
      final unread = await Api.instance.unreadRecords();
      if (mounted) setState(() => _unread = unread);
    } on ApiError {
      // The badge is a hint; the Records tab shows the real list
    }
  }

  void _booked() => setState(() {
        _appointmentsVersion++;
        _tab = 2;
      });

  void _open(int tab) {
    setState(() {
      // Opening Records or Medicines fetches anything that happened meanwhile
      if (tab == 3 && _tab != 3) _recordsVersion++;
      if (tab == 4) _medicinesOpened = true;
      _tab = tab;
    });
    if (tab == 4) medicinesChanged.value++;
    _refreshUnread();
  }

  @override
  Widget build(BuildContext context) {
    final screens = [
      ChatScreen(onBooked: _booked),
      DoctorSearchScreen(onBooked: _booked),
      AppointmentsScreen(key: ValueKey(_appointmentsVersion)),
      RecordsScreen(key: ValueKey(_recordsVersion), onChanged: _refreshUnread),
      if (_medicinesOpened) MedicinesScreen(onOpenRecords: () => _open(3)) else const SizedBox(),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: _open,
        destinations: [
          const NavigationDestination(icon: Icon(Icons.chat_bubble_outline), selectedIcon: Icon(Icons.chat_bubble), label: 'Medi'),
          const NavigationDestination(icon: Icon(Icons.search), label: 'Doctors'),
          const NavigationDestination(icon: Icon(Icons.event_outlined), selectedIcon: Icon(Icons.event), label: 'Visits'),
          NavigationDestination(
            icon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.description_outlined)),
            selectedIcon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.description)),
            label: 'Records',
          ),
          const NavigationDestination(icon: Icon(Icons.medication_outlined), selectedIcon: Icon(Icons.medication), label: 'Medicines'),
        ],
      ),
    );
  }
}
