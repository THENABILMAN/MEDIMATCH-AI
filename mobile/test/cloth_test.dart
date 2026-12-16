import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:medimatch/api/models.dart';
import 'package:medimatch/stitch/sew.dart';
import 'package:medimatch/theme.dart';
import 'package:medimatch/widgets/common.dart';
import 'package:medimatch/widgets/stages.dart';

import 'fake_server.dart';

Scene scene(Art art) => (width: 300.0, height: 200.0, pieces: [(const Rect.fromLTWH(50, 30, 200, 140), art)]);

void main() {
  test('every picture is sewn', () {
    for (final art in [
      const Face(),
      const Lotus(),
      const Numeral(105),
      const Queue(now: 4, you: 7, ahead: 3),
      const Queue(now: 4, you: 4, ahead: 0),
      const Steps(done: 2, total: 5),
      for (final picture in Picture.values) Sewn(picture),
    ]) {
      expect(sew(scene(art)), isNotEmpty, reason: art.key);
    }
  });

  test('a petal is sewn for each thing Medi knows, and all of them once it has an answer', () {
    expect(petalsSewn(null), 0);
    expect(petalsSewn(ChatNotes(findings: ['headache'], city: 'Dhaka')), 2);
    expect(petalsSewn(ChatNotes(findings: List.filled(20, 'x'))), petals - 1);
    expect(petalsSewn(ChatNotes(findings: ['headache'], likely: 'Migraine')), petals);
  });

  test('a chat reply carries what Medi has noted', () {
    final reply = ChatReply.fromJson({
      'assistant_reply': 'Where are you?',
      'notes': {
        'findings': ['headache for 3 days'],
        'city': 'Bangladesh',
        'likely': null,
      },
    });
    expect(reply.notes!.lines, ['Headache for 3 days', 'Anywhere in Bangladesh']);
    expect(ChatReply.fromJson({'assistant_reply': 'Hi'}).notes, isNull);
  });

  testWidgets('the notes say the answer is not certain', (tester) async {
    await tester.pumpWidget(app(Scaffold(body: MediNotes(ChatNotes(findings: ['headache'], likely: 'Migraine')))));
    expect(find.text('Most likely: Migraine'), findsOneWidget);
    expect(find.text('A doctor needs to confirm it.'), findsOneWidget);
  });

  testWidgets('the last patient has nobody after them', (tester) async {
    await tester.pumpWidget(app(const Scaffold(body: ServingStage(serial: 9, patient: 'Karim', after: 0))));
    expect(find.text('This is the last patient waiting.'), findsOneWidget);
    expect(find.textContaining('more after'), findsNothing);
  });

  testWidgets('a button that deletes something is red, not gold', (tester) async {
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => confirm(context, title: 'Cancel?', body: '', action: 'Cancel visit', danger: true),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    final button = tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Cancel visit'));
    expect(button.style, same(dangerButton));
  });
}
