import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/cloth.dart';
import '../widgets/common.dart';
import '../widgets/medicines.dart';

/// Every medicine the pharmacy sells. Prices and stock here are what patients see.
class StockScreen extends StatefulWidget {
  const StockScreen({super.key});

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  Timer? _wait;
  int _asked = 0;
  String _search = '';
  List<PharmacyMedicine>? _items;
  int _total = 0;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  Future<void> _load({bool more = false}) async {
    final asked = ++_asked;
    final before = more ? _items! : const <PharmacyMedicine>[];
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await Api.instance.pharmacyMedicines(search: _search, offset: before.length);
      // Only the latest search counts
      if (!mounted || asked != _asked) return;
      setState(() {
        _items = [...before, ...page.items];
        _total = page.total;
        _loading = false;
      });
    } on ApiError catch (error) {
      if (!mounted || asked != _asked) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    }
  }

  void _onText(String text) {
    _wait?.cancel();
    _wait = Timer(const Duration(milliseconds: 300), () {
      _search = text.trim();
      _load();
    });
  }

  Future<void> _edit(PharmacyMedicine medicine) async {
    final saved = await showModalBottomSheet<PharmacyMedicine>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _EditMedicine(medicine: medicine),
    );
    if (saved == null || !mounted) return;
    setState(() => _items = [for (final item in _items!) item.id == saved.id ? saved : item]);
    showMessage(context, 'Saved');
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Medicines')),
        body: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: TextField(
              key: const Key('stock-search'),
              onChanged: _onText,
              decoration: const InputDecoration(hintText: 'Search by name', prefixIcon: Icon(Icons.search)),
            ),
          ),
          Expanded(child: _list()),
        ]),
      );

  Widget _list() {
    final items = _items;
    if (items == null || (_error != null && items.isEmpty)) {
      return _error == null
          ? const Center(child: CircularProgressIndicator())
          : ErrorView(message: _error!, onRetry: _load);
    }
    if (items.isEmpty) {
      return const EmptyView(
        art: Sewn(Picture.capsule),
        title: 'No medicines found',
        body: 'Try another name.',
      );
    }
    return ListView.builder(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
      itemCount: items.length + 1,
      itemBuilder: (context, index) => index == items.length
          ? _end(items.length)
          : Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Card(
                clipBehavior: Clip.antiAlias,
                child: ListTile(
                  title: MedicineLabel(items[index]),
                  trailing: const Icon(Icons.edit_outlined),
                  onTap: () => _edit(items[index]),
                ),
              ),
            ),
    );
  }

  Widget _end(int shown) => Column(children: [
        Padding(
          padding: const EdgeInsets.all(8),
          child: Text(_error ?? '${formatCount(shown)} of ${formatCount(_total)}',
              style: const TextStyle(color: Palette.muted)),
        ),
        if (shown < _total)
          OutlinedButton(
            onPressed: _loading ? null : () => _load(more: true),
            child: Text(_loading ? 'Loading…' : 'Show more'),
          ),
      ]);
}

class _EditMedicine extends StatefulWidget {
  const _EditMedicine({required this.medicine});

  final PharmacyMedicine medicine;

  @override
  State<_EditMedicine> createState() => _EditMedicineState();
}

class _EditMedicineState extends State<_EditMedicine> {
  late final _price = TextEditingController(
    text: widget.medicine.price.toStringAsFixed(widget.medicine.price % 1 == 0 ? 0 : 2),
  );
  late bool _inStock = widget.medicine.inStock;
  bool _busy = false;
  String? _problem;

  @override
  void dispose() {
    _price.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final price = double.tryParse(_price.text.trim());
    if (price == null || !price.isFinite || price < 0.01) {
      setState(() => _problem = 'Enter a price above zero.');
      return;
    }
    setState(() {
      _busy = true;
      _problem = null;
    });
    try {
      final saved = await Api.instance.saveMedicine(widget.medicine.id, price: price, inStock: _inStock);
      if (mounted) Navigator.pop(context, saved);
    } on ApiError catch (error) {
      if (mounted) {
        setState(() {
          _busy = false;
          _problem = error.message;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + MediaQuery.viewInsetsOf(context).bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(widget.medicine.title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          Text(widget.medicine.detail, style: const TextStyle(color: Palette.muted)),
          const SizedBox(height: 16),
          TextField(
            key: const Key('medicine-price'),
            controller: _price,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(labelText: 'Price for one, in taka', errorText: _problem, errorMaxLines: 2),
          ),
          SwitchListTile(
            value: _inStock,
            onChanged: (inStock) => setState(() => _inStock = inStock),
            title: const Text('In stock'),
            contentPadding: EdgeInsets.zero,
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _busy ? null : _save, child: const Text('Save')),
        ]),
      );
}
