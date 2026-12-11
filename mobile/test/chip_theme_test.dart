import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:medimatch/theme.dart';

void main() {
  testWidgets('chip labels are dark until picked and white once picked', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Wrap(children: [
          ChoiceChip(label: const Text('On a break'), selected: false, onSelected: (_) {}),
          ChoiceChip(label: const Text('Away'), selected: true, onSelected: (_) {}),
        ]),
      ),
    ));
    Color? colour(String label) => DefaultTextStyle.of(tester.element(find.text(label))).style.color;
    // A label with no colour is painted white, which is invisible on a white sheet
    expect(colour('On a break'), Palette.ink);
    expect(colour('Away'), Colors.white);
  });
}
