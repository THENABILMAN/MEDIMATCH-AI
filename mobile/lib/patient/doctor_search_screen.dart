import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import 'account_screen.dart';
import 'doctor_detail_screen.dart';

class DoctorSearchScreen extends StatefulWidget {
  const DoctorSearchScreen({super.key, required this.onBooked});

  final VoidCallback onBooked;

  @override
  State<DoctorSearchScreen> createState() => _DoctorSearchScreenState();
}

class _DoctorSearchScreenState extends State<DoctorSearchScreen> {
  final _query = TextEditingController();
  final _city = TextEditingController();
  final _scroll = ScrollController();
  List<Specialty> _specialties = [];
  String? _specialty;
  final List<Doctor> _doctors = [];
  int _page = 0;
  int _pages = 1;
  int _total = 0;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 400) _loadMore();
    });
    Api.instance.specialties().then((list) {
      if (mounted) setState(() => _specialties = list..sort((a, b) => a.name.compareTo(b.name)));
    }, onError: (_) {});
    _search();
  }

  Future<void> _search() async {
    setState(() {
      _doctors.clear();
      _page = 0;
      _pages = 1;
    });
    await _loadMore();
  }

  Future<void> _loadMore() async {
    if (_loading || _page >= _pages) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final result = await Api.instance.searchDoctors(
        query: _query.text.trim(),
        specialty: _specialty,
        city: _city.text.trim(),
        page: _page + 1,
      );
      setState(() {
        _doctors.addAll(result.items);
        _page = result.page;
        _pages = result.totalPages;
        _total = result.total;
      });
    } on ApiError catch (error) {
      setState(() => _error = error.message);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Find a doctor'), actions: const [AccountButton()]),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Column(children: [
              TextField(
                key: const Key('doctor-query'),
                controller: _query,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: 'Doctor name, hospital or specialty',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: ListenableBuilder(
                    listenable: _query,
                    builder: (context, _) => _query.text.isEmpty
                        ? const SizedBox.shrink()
                        : IconButton(
                            tooltip: 'Clear',
                            icon: const Icon(Icons.close),
                            onPressed: () {
                              _query.clear();
                              _search();
                            },
                          ),
                  ),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String?>(
                initialValue: _specialty,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Specialty'),
                items: [
                  const DropdownMenuItem(value: null, child: Text('Any specialty')),
                  for (final specialty in _specialties)
                    DropdownMenuItem(value: specialty.name, child: Text(specialty.name, overflow: TextOverflow.ellipsis)),
                ],
                onChanged: (value) {
                  setState(() => _specialty = value);
                  _search();
                },
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _city,
                textInputAction: TextInputAction.search,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  labelText: 'City',
                  hintText: 'Dhaka, Chattogram, Sylhet…',
                  suffixIcon: IconButton(icon: const Icon(Icons.search), onPressed: _search),
                ),
              ),
            ]),
          ),
          Expanded(child: _results()),
        ]),
      );

  Widget _results() {
    if (_doctors.isEmpty && _loading) return const Center(child: CircularProgressIndicator());
    if (_doctors.isEmpty && _error != null) return ErrorView(message: _error!, onRetry: _search);
    if (_doctors.isEmpty) {
      return const EmptyView(icon: Icons.person_search_outlined, title: 'No doctors found', body: 'Check the spelling, or try fewer words or another city.');
    }
    return RefreshIndicator(
      onRefresh: _search,
      child: ListView.separated(
        controller: _scroll,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
        itemCount: _doctors.length + 1,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          if (index == 0) {
            return Text('$_total doctors', style: const TextStyle(color: Palette.muted));
          }
          final doctor = _doctors[index - 1];
          return DoctorCard(
            doctor: doctor,
            onTap: () async {
              final booked = await Navigator.push<bool>(
                context,
                MaterialPageRoute(builder: (_) => DoctorDetailScreen(doctorId: doctor.id)),
              );
              if (booked == true) widget.onBooked();
            },
          );
        },
      ),
    );
  }
}

class DoctorCard extends StatelessWidget {
  const DoctorCard({super.key, required this.doctor, required this.onTap});

  final Doctor doctor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final place = [doctor.clinicName, doctor.city].whereType<String>().where((p) => p.isNotEmpty).join(', ');
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            CircleAvatar(
              backgroundColor: Palette.primaryTint,
              foregroundColor: Palette.ink,
              child: Text(_initials(doctor.fullName), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(doctor.fullName, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                const SizedBox(height: 2),
                Text(doctor.specialtyNames, style: const TextStyle(color: Palette.muted)),
                if (place.isNotEmpty) Text(place, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(color: Palette.muted)),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  doctor.isDirectory ? Tag.notVerified : Tag.verification(doctor.verificationStatus),
                  if (doctor.yearsExperience != null) Text('${doctor.yearsExperience} yrs', style: const TextStyle(fontWeight: FontWeight.w600)),
                  if (doctor.consultationFee != null) Text(formatFee(doctor.consultationFee)),
                ]),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

String _initials(String name) {
  final words = name.replaceAll(RegExp(r'^(Dr\.?|Prof\.?)\s+', caseSensitive: false), '').split(RegExp(r'\s+'));
  return words.where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
}
