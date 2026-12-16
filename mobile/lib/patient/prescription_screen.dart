import 'package:material_ui/material_ui.dart';

import '../api/api.dart';
import '../api/models.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/medicines.dart';
import 'cart_screen.dart';

/// The patient compares what was read with their prescription, then chooses what joins the cart.
class PrescriptionScreen extends StatelessWidget {
  PrescriptionScreen.photo(PrescriptionRead read, {super.key})
      : prescriptionId = read.id,
        recordId = null,
        _read = read.lines;

  const PrescriptionScreen.record(String id, {super.key})
      : recordId = id,
        prescriptionId = null,
        _read = null;

  final String? prescriptionId;
  final String? recordId;
  final List<ReadLine>? _read;

  @override
  Widget build(BuildContext context) {
    final read = _read;
    return Scaffold(
      appBar: AppBar(title: Text(recordId == null ? 'Check your medicines' : 'From your doctor')),
      body: read != null
          ? _CheckLines(lines: read, prescriptionId: prescriptionId)
          : Loader<List<ReadLine>>(
              load: () => Api.instance.recordMedicines(recordId!),
              builder: (context, lines, _) => _CheckLines(lines: lines, recordId: recordId),
            ),
    );
  }
}

const _leaveOut = 'leave-out';

class _Choice {
  /// Only an exact product that is in stock is chosen for the patient. Everything else is theirs to pick.
  _Choice(ReadLine line)
      : medicineId = switch (line.match) {
          'none' => _leaveOut,
          'sure' when line.options.isNotEmpty && line.options.first.inStock => line.options.first.id,
          _ => null,
        },
        quantity = line.quantity ?? 1 {
    showAll = medicineId == null;
  }

  /// A product, [_leaveOut], or null while the patient has not decided
  String? medicineId;
  int quantity;

  /// An exact match shows only itself until the patient wants another, so the page stays short
  late bool showAll;

  bool get taking => medicineId != null && medicineId != _leaveOut;
}

class _CheckLines extends StatefulWidget {
  const _CheckLines({required this.lines, this.prescriptionId, this.recordId});

  final List<ReadLine> lines;
  final String? prescriptionId;
  final String? recordId;

  @override
  State<_CheckLines> createState() => _CheckLinesState();
}

class _CheckLinesState extends State<_CheckLines> {
  late final _choices = [for (final line in widget.lines) _Choice(line)];
  bool _busy = false;
  bool _addedFromSearch = false;

  Future<bool> _add(Map<String, int> quantities) async {
    try {
      await Api.instance.addToCart(quantities, prescriptionId: widget.prescriptionId, recordId: widget.recordId);
      medicinesChanged.value++;
      return true;
    } on ApiError catch (error) {
      if (mounted) showMessage(context, error.message);
      return false;
    }
  }

  Future<void> _addAll() async {
    // Two lines can be the same product, such as one for the morning and one for the night
    final totals = <String, int>{};
    for (final choice in _choices.where((choice) => choice.taking)) {
      final sum = (totals[choice.medicineId!] ?? 0) + choice.quantity;
      totals[choice.medicineId!] = sum.clamp(1, maxQuantity);
    }
    setState(() => _busy = true);
    final added = await _add(totals);
    if (!mounted) return;
    setState(() => _busy = false);
    // Replaced, so coming back from the cart cannot add everything a second time
    if (added) _openCart();
  }

  void _openCart() => Navigator.pushReplacement(context, MaterialPageRoute(builder: (_) => const CartScreen()));

  Future<void> _addFound(PharmacyMedicine medicine) async {
    if (await _add({medicine.id: 1}) && mounted) {
      setState(() => _addedFromSearch = true);
      showMessage(context, '${medicine.title} is in your cart');
    }
  }

  @override
  Widget build(BuildContext context) => Column(children: [
        Expanded(
          // A column, so a line keeps what was typed in it when it scrolls out of view
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(
                  widget.recordId != null
                      ? 'These are from the record your doctor sent. Check each one, then add them to your cart.'
                      : 'Compare each line with your prescription. Nothing is added to your cart until you say so.',
                  style: const TextStyle(color: Palette.muted),
                ),
              ),
              if (widget.prescriptionId != null) Panel(children: [PrescriptionPhoto(id: widget.prescriptionId!)]),
              if (widget.prescriptionId != null && widget.lines.isEmpty)
                const WarningBox(
                  'We could not read this photo. It is saved and the pharmacy will see it. Search for each medicine '
                  'below, or go back and send a clearer photo.',
                ),
              for (final (index, line) in widget.lines.indexed) _line(line, _choices[index]),
              Panel(title: 'Is something missing?', children: [
                const Text('Search for a medicine that is on your prescription.', style: TextStyle(color: Palette.muted)),
                const SizedBox(height: 12),
                MedicineSearch(onAdd: _addFound),
              ]),
            ]),
          ),
        ),
        _bottomBar(),
      ]);

  Widget _bottomBar() {
    final undecided = _choices.where((choice) => choice.medicineId == null).length;
    final taking = _choices.where((choice) => choice.taking).length;
    return Material(
      color: Palette.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (undecided > 0)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  '$undecided ${undecided == 1 ? 'medicine still needs' : 'medicines still need'} your choice.',
                  textAlign: TextAlign.center,
                ),
              ),
            if (taking == 0 && _addedFromSearch)
              FilledButton(onPressed: _openCart, child: const Text('Go to cart'))
            else
              FilledButton(
                onPressed: _busy || undecided > 0 || taking == 0 ? null : _addAll,
                child: Text(taking == 0
                    ? 'Choose a medicine to add'
                    : 'Add $taking ${taking == 1 ? 'medicine' : 'medicines'} to cart'),
              ),
          ]),
        ),
      ),
    );
  }

  Widget _line(ReadLine line, _Choice choice) => Panel(children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(line.title, style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 16)),
              if (line.directions.isNotEmpty) Text(line.directions, style: const TextStyle(color: Palette.muted)),
            ]),
          ),
          const SizedBox(width: 8),
          switch (line.match) {
            'sure' => const Tag('Found', color: Palette.success, background: Palette.successTint),
            'check' => const Tag('Please choose', color: Palette.warning, background: Palette.warningTint),
            _ => const Tag('Not found'),
          },
        ]),
        const SizedBox(height: 8),
        if (line.match == 'check')
          Text(line.suggestion == null
              ? 'We are not sure enough to recommend one. Choose the one on your prescription, or ask your pharmacist.'
              : 'We put our recommendation first. Compare it with your prescription, then choose.'),
        if (line.match == 'none')
          const Text('Lazz Pharma has nothing with this name. Search for it below in case it was read wrong.')
        else if (!choice.showAll) ...[
          MedicineLabel(line.options.firstWhere((option) => option.id == choice.medicineId)),
          TextButton(
            style: TextButton.styleFrom(padding: EdgeInsets.zero),
            onPressed: () => setState(() => choice.showAll = true),
            child: Text('Change or leave out', semanticsLabel: 'Change or leave out ${line.title}'),
          ),
        ] else
          RadioGroup<String>(
            groupValue: choice.medicineId,
            onChanged: (id) => setState(() => choice.medicineId = id),
            child: Column(children: [
              for (final (index, option) in line.options.indexed)
                RadioListTile<String>(
                  value: option.id,
                  enabled: option.inStock,
                  contentPadding: EdgeInsets.zero,
                  title: index == 0 && line.suggestion != null
                      ? _Suggested(option, line.suggestion!)
                      : MedicineLabel(option),
                ),
              const RadioListTile<String>(
                value: _leaveOut,
                contentPadding: EdgeInsets.zero,
                title: Text('Leave this out'),
              ),
            ]),
          ),
        if (choice.taking) ...[
          const Divider(height: 20),
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('How many', style: TextStyle(fontWeight: FontWeight.w700)),
                Text(
                  line.quantity == null ? 'The dose was not clear. Enter how many you need.' : 'For the whole course',
                  style: const TextStyle(color: Palette.muted, fontSize: 13),
                ),
              ]),
            ),
            const SizedBox(width: 8),
            QuantityPicker(
              name: line.title,
              value: choice.quantity,
              onChanged: (quantity) => setState(() => choice.quantity = quantity),
            ),
          ]),
        ],
      ]);
}

/// The option we point the patient at, and why. They still choose it themselves.
class _Suggested extends StatelessWidget {
  const _Suggested(this.medicine, this.suggestion);

  final PharmacyMedicine medicine;
  final String suggestion;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(child: MedicineLabel(medicine)),
          const SizedBox(width: 8),
          if (suggestion == 'closest')
            const Tag('Closest match', color: Palette.warning, background: Palette.warningTint)
          else
            const Tag('Recommended', color: Palette.success, background: Palette.successTint),
        ]),
        const SizedBox(height: 4),
        Text(
          switch (suggestion) {
            'exact' => 'Exactly what is prescribed',
            'same' => 'Same medicine and strength, lowest price',
            _ => 'Closest to what we read. Check your prescription',
          },
          style: const TextStyle(fontSize: 13),
        ),
      ]);
}
