import 'package:material_ui/material_ui.dart';

import '../api/models.dart';
import '../theme.dart';
import 'cloth.dart';
import 'common.dart';
import 'desk.dart';

/// The patient's next visit. Before the chamber opens it shows their serial. Once it has, it shows the
/// queue: the gold thread has reached whoever is being seen, and the knots are patients still ahead, up to
/// as many as fit. The number is always written above them.
class VisitStage extends StatelessWidget {
  const VisitStage(this.visit, {super.key});

  final Appointment visit;

  @override
  Widget build(BuildContext context) {
    final serial = visit.serialNo!;
    final ahead = visit.patientsAhead;
    final serving = visit.nowServing;
    final news = chamberLine(visit);
    final place = [
      if (visit.opens != null) formatDay(visit.opens!),
      if (visit.start != null) 'turn about ${formatTime(visit.start!)}',
    ].join(' · ');

    if (visit.status != 'booked' || ahead == null || serving == null) {
      return Cloth(
        radius: 0,
        child: Row(children: [
          Expanded(
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              heightFactor: 1,
              child: Motif.quiet(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Serial $serial', style: Headings.large.copyWith(color: Colors.white)),
                  const SizedBox(height: 4),
                  Text(place),
                  if (news.isNotEmpty) Text(news, style: const TextStyle(fontWeight: FontWeight.w700)),
                ]),
              ),
            ),
          ),
          const SizedBox(width: 24),
          SizedBox(width: 84, height: 96, child: Motif(Numeral(serial))),
        ]),
      );
    }
    return Cloth(
      radius: 0,
      padding: EdgeInsets.zero,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
          child: Motif.quiet(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(
                ahead == 0 ? 'It is your turn' : '$ahead ahead of you',
                style: Headings.large.copyWith(color: Colors.white),
              ),
              const SizedBox(height: 4),
              Text('Now serving serial $serving. You are serial $serial.'),
              if (visit.start != null && ahead > 0) Text('Your turn is about ${formatTime(visit.start!)}.'),
              if (news.isNotEmpty) Text(news, style: const TextStyle(fontWeight: FontWeight.w700)),
            ]),
          ),
        ),
        SizedBox(height: 210, child: Motif(Queue(now: serving, you: serial, ahead: ahead))),
      ]),
    );
  }
}

/// Who is with the doctor now and who comes next, large enough to read across the chamber.
class ServingStage extends StatelessWidget {
  const ServingStage({super.key, required this.serial, required this.patient, this.next, required this.after});

  final int serial;
  final String patient;
  final ({int serial, String patient})? next;

  /// How many are still to be seen after this patient
  final int after;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Cloth(
          child: Row(children: [
            Expanded(
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                heightFactor: 1,
                child: Motif.quiet(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('With the doctor now, serial $serial'),
                    Text(patient, style: Headings.large.copyWith(color: Colors.white)),
                    const SizedBox(height: 12),
                    Text(next == null
                        ? 'This is the last patient waiting.'
                        : 'Next: serial ${next!.serial}, ${next!.patient}'),
                    if (after > 0) Text('$after more after this patient'),
                  ]),
                ),
              ),
            ),
            const SizedBox(width: 24),
            SizedBox(width: 92, height: 112, child: Motif(Numeral(serial))),
          ]),
        ),
      );
}

/// A gold thread drawn down through the order's steps, with a flower at the one it has reached.
class OrderProgress extends StatelessWidget {
  const OrderProgress(this.order, {super.key});

  final MedicineOrder order;

  @override
  Widget build(BuildContext context) {
    final steps = [
      ('Order sent', order.placedAt),
      ('Prescription checked and accepted', order.acceptedAt),
      ('Medicines packed', order.packedAt),
      ('On the way', order.sentAt),
      ('Delivered', order.status == 'delivered' ? order.closedAt : null),
    ]
        // A stopped order has no steps left to wait for
        .where((step) => step.$2 != null || !order.isStopped)
        .toList();
    final done = steps.where((step) => step.$2 != null).length;
    final row = MediaQuery.textScalerOf(context).scale(84);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Cloth(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Motif.quiet(
            child: Semantics(
              header: true,
              child: Text('Where it is', style: Headings.medium.copyWith(color: Colors.white)),
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            height: row * steps.length,
            child: Row(children: [
              SizedBox(width: 60, child: Motif(Steps(done: done, total: steps.length))),
              const SizedBox(width: 24),
              Expanded(
                child: Motif.quiet(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    for (final (i, (label, time)) in steps.indexed)
                      SizedBox(
                        height: row,
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              maxLines: 2,
                              style: i == done - 1
                                  ? Headings.small.copyWith(color: Colors.white, height: 1.15)
                                  : const TextStyle(height: 1.2),
                            ),
                            if (time != null) Text(formatDateTime(time), style: const TextStyle(fontSize: 14)),
                          ],
                        ),
                      ),
                  ]),
                ),
              ),
            ]),
          ),
          if (order.isStopped) ...[
            const SizedBox(height: 16),
            Motif.quiet(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  [
                    order.status == 'rejected' ? 'Turned down' : 'Cancelled',
                    if (order.closedAt != null) formatDateTime(order.closedAt!),
                  ].join(' · '),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if ((order.closedReason ?? '').isNotEmpty) Text('Reason: ${order.closedReason}'),
              ]),
            ),
          ],
        ]),
      ),
    );
  }
}

/// One petal for each thing Medi has noted, and the whole flower once it has an answer.
int petalsSewn(ChatNotes? notes) {
  if (notes == null) return 0;
  if (notes.likely != null) return petals;
  return (notes.findings.length + (notes.city == null ? 0 : 1)).clamp(0, petals - 1);
}

/// Above the chat: a flower that fills in as Medi understands. Tapping opens everything it has noted,
/// so the patient can correct it.
class MediNotes extends StatelessWidget {
  const MediNotes(this.notes, {super.key});

  final ChatNotes? notes;

  @override
  Widget build(BuildContext context) {
    final notes = this.notes;
    final empty = notes == null || notes.isEmpty;
    final likely = notes?.likely;
    final (title, line) = empty
        ? ('Tell Medi how you feel', 'Each thing you say sews a petal.')
        : likely != null
            ? ('Most likely: $likely', 'A doctor needs to confirm it.')
            : ('What Medi knows so far', notes.lines.reversed.join(', '));
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
      child: Semantics(
        button: !empty,
        hint: empty ? null : 'Opens everything Medi has noted',
        child: GestureDetector(
          onTap: empty ? null : () => _open(context, notes),
          child: Cloth(
            padding: const EdgeInsets.fromLTRB(14, 10, 20, 10),
            child: Row(children: [
              SizedBox.square(dimension: 64, child: Motif(Lotus(done: petalsSewn(notes)))),
              const SizedBox(width: 26),
              Expanded(
                child: Align(
                  alignment: AlignmentDirectional.centerStart,
                  heightFactor: 1,
                  child: Motif.quiet(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: Headings.small.copyWith(color: Colors.white, height: 1.15),
                      ),
                      Text(line, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 15)),
                    ]),
                  ),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  void _open(BuildContext context, ChatNotes notes) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
            child: Cloth(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                SizedBox(height: 190, child: Motif(Lotus(done: petalsSewn(notes)))),
                const SizedBox(height: 32),
                Motif.quiet(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('What Medi knows so far', style: Headings.medium.copyWith(color: Colors.white)),
                    const SizedBox(height: 4),
                    const Text('If something is wrong, just say so in the chat.'),
                    const SizedBox(height: 12),
                    for (final line in notes.lines)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 6),
                        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Container(
                            width: 14,
                            height: 4,
                            margin: const EdgeInsets.only(top: 10, right: 12),
                            decoration: BoxDecoration(color: Palette.rose, borderRadius: BorderRadius.circular(2)),
                          ),
                          Expanded(child: Text(line)),
                        ]),
                      ),
                  ]),
                ),
                if (notes.likely != null) ...[
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(color: Palette.surface, borderRadius: BorderRadius.circular(14)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text('Most likely: ${notes.likely}', style: Headings.small),
                      const Text(
                        'This is not certain. A doctor needs to confirm it.',
                        style: TextStyle(color: Palette.muted),
                      ),
                    ]),
                  ),
                ],
              ]),
            ),
          ),
        ),
      );
}
