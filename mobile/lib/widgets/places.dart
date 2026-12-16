import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// A box that opens a list of places to search and pick from.
class PlaceField extends StatelessWidget {
  const PlaceField({
    super.key,
    required this.label,
    required this.value,
    required this.options,
    required this.onChanged,
    this.error,
  });

  final String label;
  final String value;

  /// Asked for when the box is tapped. Null means the list could not be had
  final Future<List<String>?> Function() options;
  final ValueChanged<String> onChanged;

  /// Shown when nothing is chosen. Null when the place is optional
  final String? error;

  @override
  Widget build(BuildContext context) => FormField<String>(
        // Built again when the choice changes, so an old error goes away
        key: ValueKey('$label $value'),
        validator: (_) => value.isEmpty ? error : null,
        builder: (field) => Semantics(
          button: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => _choose(context),
            child: InputDecorator(
              isEmpty: value.isEmpty,
              decoration: InputDecoration(
                labelText: label,
                errorText: field.errorText,
                suffixIcon: const Icon(Icons.arrow_drop_down),
              ),
              child: value.isEmpty ? null : Text(value),
            ),
          ),
        ),
      );

  Future<void> _choose(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final found = await options();
    if (found == null || !context.mounted) return;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _PlaceList(title: label, places: found),
    );
    if (chosen != null) onChanged(chosen);
  }
}

class _PlaceList extends StatefulWidget {
  const _PlaceList({required this.title, required this.places});

  final String title;
  final List<String> places;

  @override
  State<_PlaceList> createState() => _PlaceListState();
}

class _PlaceListState extends State<_PlaceList> {
  String _search = '';

  @override
  Widget build(BuildContext context) {
    final found = widget.places.where((place) => place.toLowerCase().contains(_search)).toList();
    return SafeArea(
      child: Padding(
        // Above the keyboard
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: SizedBox(
          height: MediaQuery.sizeOf(context).height * 0.6,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 24, 16, 8),
              child: TextField(
                key: const Key('place-search'),
                onChanged: (text) => setState(() => _search = text.trim().toLowerCase()),
                decoration: InputDecoration(labelText: widget.title, prefixIcon: const Icon(Icons.search)),
              ),
            ),
            Expanded(
              child: found.isEmpty
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('Nothing matches.', style: TextStyle(color: Palette.muted)),
                    )
                  : ListView.builder(
                      itemCount: found.length,
                      itemBuilder: (context, index) => ListTile(
                        title: Text(found[index]),
                        onTap: () => Navigator.pop(context, found[index]),
                      ),
                    ),
            ),
          ]),
        ),
      ),
    );
  }
}
