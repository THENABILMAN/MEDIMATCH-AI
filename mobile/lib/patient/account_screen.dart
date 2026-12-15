import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../main.dart';
import '../theme.dart';
import '../widgets/common.dart';

/// Opens the account screen from the top of each patient tab.
class AccountButton extends StatelessWidget {
  const AccountButton({super.key});

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Account',
        icon: const Icon(Icons.account_circle_outlined),
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const AccountScreen())),
      );
}

class AccountScreen extends StatelessWidget {
  const AccountScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final auth = AuthScope.of(context);
    final profile = auth.profile;
    // Signed out, while this screen is still closing
    if (profile == null) return const Scaffold();
    final isPatient = profile.role == 'patient';
    return Scaffold(
      appBar: AppBar(title: const Text('Account')),
      body: ListView(padding: const EdgeInsets.all(16), children: [
        Card(
          child: ListTile(
            contentPadding: const EdgeInsets.all(16),
            leading: const CircleAvatar(
              radius: 24,
              backgroundColor: Palette.primary,
              foregroundColor: Colors.white,
              child: Icon(Icons.person),
            ),
            title: Text(profile.fullName, style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text([profile.email, profile.phone].whereType<String>().join('\n')),
            trailing: IconButton(
              tooltip: 'Edit',
              icon: const Icon(Icons.edit_outlined),
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => const _EditProfile(),
              ),
            ),
          ),
        ),
        const SizedBox(height: 16),
        Card(
          child: Column(children: [
            if (isPatient)
              ListTile(
                leading: const Icon(Icons.delete_sweep_outlined),
                title: const Text('Delete my chat history'),
                subtitle: const Text('Erases every conversation with Medi'),
                onTap: () => _deleteChats(context),
              ),
            ListTile(
              leading: const Icon(Icons.call_outlined, color: Palette.danger),
              title: const Text('Emergency: call 999'),
              onTap: callEmergency,
            ),
            ListTile(
              leading: const Icon(Icons.logout),
              title: const Text('Sign out'),
              onTap: () {
                // A patient opens this over the tabs, so it closes before the sign in screen shows
                Navigator.popUntil(context, (route) => route.isFirst);
                auth.signOut();
              },
            ),
          ]),
        ),
        const SizedBox(height: 24),
        const Center(child: Wordmark(size: 16)),
      ]),
    );
  }

  Future<void> _deleteChats(BuildContext context) async {
    final ok = await confirm(
      context,
      title: 'Delete your chat history?',
      body: 'Every conversation with Medi is erased. This cannot be undone.',
      action: 'Delete',
      danger: true,
    );
    if (!ok) return;
    try {
      await Api.instance.deleteChatHistory();
      if (context.mounted) showMessage(context, 'Chat history deleted. Restart the chat to begin again.');
    } on ApiError catch (error) {
      if (context.mounted) showMessage(context, error.message);
    }
  }
}

class _EditProfile extends StatefulWidget {
  const _EditProfile();

  @override
  State<_EditProfile> createState() => _EditProfileState();
}

class _EditProfileState extends State<_EditProfile> {
  late final _name = TextEditingController(text: AuthScope.of(context).profile!.fullName);
  late final _phone = TextEditingController(text: AuthScope.of(context).profile!.phone ?? '');
  bool _busy = false;

  Future<void> _save() async {
    setState(() => _busy = true);
    final auth = AuthScope.of(context);
    try {
      await Api.instance.updateMe(fullName: _name.text.trim(), phone: _phone.text.trim());
      await auth.refresh();
      if (mounted) Navigator.pop(context);
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text('Your details', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          TextField(controller: _name, decoration: const InputDecoration(labelText: 'Full name')),
          const SizedBox(height: 12),
          TextField(controller: _phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone')),
          const SizedBox(height: 20),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
        ]),
      );
}
