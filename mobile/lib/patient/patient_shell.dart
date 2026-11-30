import 'package:material_ui/material_ui.dart';

import 'account_screen.dart';
import 'appointments_screen.dart';
import 'chat_screen.dart';
import 'doctor_search_screen.dart';

class PatientShell extends StatefulWidget {
  const PatientShell({super.key});

  @override
  State<PatientShell> createState() => _PatientShellState();
}

class _PatientShellState extends State<PatientShell> {
  int _tab = 0;
  // Bumped after a booking, so the appointments tab reloads
  int _appointmentsVersion = 0;

  void _booked() => setState(() {
        _appointmentsVersion++;
        _tab = 2;
      });

  @override
  Widget build(BuildContext context) {
    final screens = [
      ChatScreen(onBooked: _booked),
      DoctorSearchScreen(onBooked: _booked),
      AppointmentsScreen(key: ValueKey(_appointmentsVersion)),
      const AccountScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() => _tab = tab),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.chat_bubble_outline), selectedIcon: Icon(Icons.chat_bubble), label: 'Medi'),
          NavigationDestination(icon: Icon(Icons.search), label: 'Doctors'),
          NavigationDestination(icon: Icon(Icons.event_outlined), selectedIcon: Icon(Icons.event), label: 'Appointments'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Account'),
        ],
      ),
    );
  }
}
