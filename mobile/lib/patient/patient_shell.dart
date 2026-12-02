import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import 'account_screen.dart';
import 'appointments_screen.dart';
import 'chat_screen.dart';
import 'doctor_search_screen.dart';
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

  @override
  Widget build(BuildContext context) {
    final screens = [
      ChatScreen(onBooked: _booked),
      DoctorSearchScreen(onBooked: _booked),
      AppointmentsScreen(key: ValueKey(_appointmentsVersion)),
      RecordsScreen(key: ValueKey(_recordsVersion), onChanged: _refreshUnread),
      const AccountScreen(),
    ];
    return Scaffold(
      body: IndexedStack(index: _tab, children: screens),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (tab) => setState(() {
          // Opening Records fetches anything new that was sent meanwhile
          if (tab == 3 && _tab != 3) _recordsVersion++;
          _tab = tab;
          _refreshUnread();
        }),
        destinations: [
          const NavigationDestination(icon: Icon(Icons.chat_bubble_outline), selectedIcon: Icon(Icons.chat_bubble), label: 'Medi'),
          const NavigationDestination(icon: Icon(Icons.search), label: 'Doctors'),
          const NavigationDestination(icon: Icon(Icons.event_outlined), selectedIcon: Icon(Icons.event), label: 'Visits'),
          NavigationDestination(
            icon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.description_outlined)),
            selectedIcon: Badge(isLabelVisible: _unread > 0, label: Text('$_unread'), child: const Icon(Icons.description)),
            label: 'Records',
          ),
          const NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Account'),
        ],
      ),
    );
  }
}
