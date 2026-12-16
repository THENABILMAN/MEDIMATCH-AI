import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../main.dart';
import '../patient/account_screen.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import '../widgets/desk.dart';
import 'days_screen.dart';
import 'inbox_screen.dart';
import 'today_screen.dart';

/// The app for a chamber assistant: the day's call order, the coming days, and patients' messages.
class AssistantShell extends StatelessWidget {
  const AssistantShell({super.key});

  @override
  Widget build(BuildContext context) => Loader<List<AssistedDoctor>>(
        load: Api.instance.assistedDoctors,
        builder: (context, doctors, reload) => doctors.isEmpty
            ? Scaffold(
                body: EmptyView(
                  art: const Sewn(Picture.person),
                  title: 'No doctors yet',
                  body: 'A doctor adds you as their assistant on the Chikitsync website using your Gmail. Then pull to try again.',
                  action: Wrap(spacing: 8, children: [
                    FilledButton(onPressed: reload, child: const Text('Try again')),
                    OutlinedButton(onPressed: AuthScope.of(context).signOut, child: const Text('Sign out')),
                  ]),
                ),
              )
            : _Desk(doctors: doctors),
      );
}

class _Desk extends StatefulWidget {
  const _Desk({required this.doctors});

  final List<AssistedDoctor> doctors;

  @override
  State<_Desk> createState() => _DeskState();
}

class _DeskState extends State<_Desk> {
  int _tab = 0;
  late AssistedDoctor _doctor = widget.doctors.first;
  String _day = dhakaDay(DateTime.now());

  /// Shown only to an assistant who works for more than one doctor.
  Widget? get _picker => widget.doctors.length < 2
      ? null
      : PopupMenuButton<AssistedDoctor>(
          tooltip: 'Choose doctor',
          icon: const Icon(Icons.swap_horiz),
          onSelected: (doctor) => setState(() => _doctor = doctor),
          itemBuilder: (_) => [
            for (final doctor in widget.doctors)
              CheckedPopupMenuItem(value: doctor, checked: doctor == _doctor, child: Text(doctor.fullName)),
          ],
        );

  @override
  Widget build(BuildContext context) => Scaffold(
        body: IndexedStack(index: _tab, children: [
          TodayScreen(
            key: ValueKey('today-${_doctor.doctorId}-$_day'),
            doctor: _doctor,
            day: _day,
            onDay: (day) => setState(() => _day = day),
            picker: _picker,
          ),
          DaysScreen(
            key: ValueKey('days-${_doctor.doctorId}'),
            doctor: _doctor,
            picker: _picker,
            onOpen: (day) => setState(() {
              _day = day;
              _tab = 0;
            }),
          ),
          InboxScreen(key: ValueKey('inbox-${_doctor.doctorId}'), doctor: _doctor, picker: _picker),
          const AccountScreen(),
        ]),
        bottomNavigationBar: NavigationBar(
          selectedIndex: _tab,
          onDestinationSelected: (tab) => setState(() => _tab = tab),
          destinations: const [
            NavigationDestination(icon: Icon(Icons.today_outlined), selectedIcon: Icon(Icons.today), label: 'Today'),
            NavigationDestination(icon: Icon(Icons.date_range_outlined), selectedIcon: Icon(Icons.date_range), label: 'Days'),
            NavigationDestination(icon: Icon(Icons.forum_outlined), selectedIcon: Icon(Icons.forum), label: 'Messages'),
            NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Account'),
          ],
        ),
      );
}
