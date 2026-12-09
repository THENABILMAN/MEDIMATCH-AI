import 'package:material_ui/material_ui.dart';

import '../patient/account_screen.dart';
import '../patient/appointments_screen.dart';
import 'availability_screen.dart';
import 'patients_screen.dart';
import 'practice_screen.dart';

class DoctorShell extends StatefulWidget {
  const DoctorShell({super.key});

  @override
  State<DoctorShell> createState() => _DoctorShellState();
}

class _DoctorShellState extends State<DoctorShell> {
  int _tab = 0;
  int _patientsVersion = 0;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: _tab, children: [
          const AppointmentsScreen(forDoctor: true),
          PatientsScreen(key: ValueKey(_patientsVersion)),
          const AvailabilityScreen(),
          const PracticeScreen(),
          const AccountScreen(),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (tab) => setState(() {
            // New bookings and reports show up when the tab is opened again
            if (tab == 1 && _tab != 1) _patientsVersion++;
            _tab = tab;
          }),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.event_outlined), selectedIcon: Icon(Icons.event), label: 'Visits'),
            NavigationDestination(icon: Icon(Icons.people_outline), selectedIcon: Icon(Icons.people), label: 'Patients'),
            NavigationDestination(icon: Icon(Icons.event_note_outlined), selectedIcon: Icon(Icons.event_note), label: 'Chamber'),
            NavigationDestination(icon: Icon(Icons.medical_services_outlined), selectedIcon: Icon(Icons.medical_services), label: 'Practice'),
            NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Account'),
          ],
        ),
      );
}
