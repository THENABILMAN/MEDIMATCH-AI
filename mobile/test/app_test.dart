import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:medimatch/api/api.dart';
import 'package:medimatch/api/models.dart';
import 'package:medimatch/assistant/today_screen.dart';
import 'package:medimatch/auth/auth_screens.dart';
import 'package:medimatch/widgets/desk.dart';
import 'package:medimatch/doctor/record_editor_screen.dart';
import 'package:medimatch/patient/records_screen.dart';
import 'package:medimatch/patient/appointments_screen.dart';
import 'package:medimatch/patient/doctor_detail_screen.dart';
import 'package:medimatch/patient/doctor_search_screen.dart';
import 'package:medimatch/patient/pay_deposit_screen.dart';
import 'package:medimatch/widgets/common.dart';

final soon = DateTime.now().add(const Duration(days: 2)).toUtc().toIso8601String();
final later = DateTime.now().add(const Duration(days: 2, minutes: 30)).toUtc().toIso8601String();

Json doctorJson({String source = 'registered', Object? fee = 800}) => {
      'id': 'd1',
      'full_name': 'Dr. Ayesha Rahman',
      'verification_status': 'approved',
      'specialties': [
        {'id': 's1', 'name': 'Neurology'},
      ],
      'qualifications': ['MBBS', 'FCPS'],
      'years_experience': 12,
      'consultation_fee': fee,
      'clinic_name': 'Square Hospital',
      'city': 'Dhaka',
      'listing_source': source,
    };

Json recordJson() => {
      'id': 'r1',
      'status': 'sent',
      'doctor': {
        'id': 'd1',
        'full_name': 'Dr. Ayesha Rahman',
        'specialties': ['Neurology'],
        'qualifications': ['MBBS', 'FCPS'],
        'clinic_name': 'Square Hospital',
        'city': 'Dhaka',
        'bmdc_number': 'A12345',
      },
      'patient': {'id': 'p1', 'full_name': 'Rima Akter'},
      'diagnosis': 'Most likely a migraine',
      'medicines': [
        {'name': 'Napa 500 mg', 'dose': '1 tablet', 'frequency': '1+0+1', 'duration': '5 days', 'instructions': 'After meals'},
      ],
      'tests': [
        {'name': 'CBC', 'note': ''},
      ],
      'advice': 'Rest and drink water.',
      'sent_at': soon,
      'created_at': soon,
      'reports': [],
    };

PatientDetail patientDetail() => PatientDetail.fromJson({
      'patient': {'id': 'p1', 'full_name': 'Rima Akter', 'visits': 1, 'records': 0, 'new_reports': 0},
      'visits': [
        {'appointment_id': 'a1', 'status': 'booked', 'start_time': soon},
      ],
      'records': [],
    });

/// A fake MediMatch API. Records every request it gets.
class FakeServer {
  final requests = <http.Request>[];
  final routes = <String, Object? Function(http.Request)>{};

  void on(String route, Object? Function(http.Request) reply) => routes[route] = reply;

  Api get api => Api(
        token: () => 'test-token',
        client: MockClient((request) async {
          requests.add(request);
          final reply = routes['${request.method} ${request.url.path}'];
          if (reply == null) return http.Response(jsonEncode({'detail': 'Not found'}), 404);
          final body = reply(request);
          if (body is http.Response) return body;
          return http.Response.bytes(utf8.encode(jsonEncode(body)), 200, headers: {'content-type': 'application/json'});
        }),
      );
}

Widget app(Widget child) => MaterialApp(home: child);

/// A phone screen long enough that a whole form is built without scrolling.
void tall(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(420, 4000);
  addTearDown(tester.view.reset);
}

void main() {
  group('models', () {
    test('a directory doctor keeps unknown values unknown', () {
      final doctor = Doctor.fromJson(doctorJson(source: 'directory', fee: null)..['years_experience'] = null);
      expect(doctor.isDirectory, isTrue);
      expect(doctor.consultationFee, isNull);
      expect(doctor.yearsExperience, isNull);
      expect(formatFee(doctor.consultationFee), 'Fee not listed');
    });

    test('a chat reply carries its emergency flag, doctors and chips', () {
      final reply = ChatReply.fromJson({
        'assistant_reply': 'Most likely migraine.',
        'is_emergency': false,
        'recommendations': [
          {'id': 'd1', 'full_name': 'Dr. A', 'specialties': [{'name': 'Neurology'}], 'match_explanation': 'x', 'online_booking': false},
        ],
        'chips': [
          {'label': 'Any city'},
        ],
      });
      expect(reply.message.fromPatient, isFalse);
      expect(reply.message.recommendations.single.onlineBooking, isFalse);
      expect(reply.chips, ['Any city']);
    });

    test('an appointment reads the doctor and patient it comes with', () {
      final appointment = Appointment.fromJson({
        'id': 'a1',
        'status': 'booked',
        'start_time': soon,
        'doctor': {'full_name': 'Dr. A', 'clinic_name': 'Square', 'city': 'Dhaka', 'specialties': ['Neurology']},
        'patient': {'full_name': 'Rahim', 'phone': '017'},
      });
      expect(appointment.isUpcoming, isTrue);
      expect(appointment.doctorPlace, 'Square, Dhaka');
      expect(appointment.patientName, 'Rahim');
    });
  });

  group('api', () {
    test('sends the token and reads a list', () async {
      final server = FakeServer()..on('GET /specialties', (_) => [{'id': 's1', 'name': 'ENT'}]);
      final specialties = await server.api.specialties();
      expect(specialties.single.name, 'ENT');
      expect(server.requests.single.headers['Authorization'], 'Bearer test-token');
    });

    test('shows the server reason for a failure', () async {
      final server = FakeServer()
        ..on('POST /appointments', (_) => http.Response(jsonEncode({'detail': 'That time was just taken.'}), 409));
      expect(
        () => server.api.book('d1', '2030-01-05'),
        throwsA(isA<ApiError>().having((e) => e.message, 'message', 'That time was just taken.')),
      );
    });

    test('a validation error shows its first message', () async {
      final server = FakeServer()
        ..on('PATCH /me', (_) => http.Response(jsonEncode({'detail': [{'msg': 'Name is too short'}]}), 422));
      expect(() => server.api.updateMe(fullName: 'A'), throwsA(isA<ApiError>().having((e) => e.message, 'm', 'Name is too short')));
    });

    test('an unreachable server says so in plain words', () async {
      final api = Api(token: () => null, client: MockClient((_) async => throw Exception('offline')));
      expect(() => api.specialties(), throwsA(isA<ApiError>().having((e) => e.status, 'status', 0)));
    });

    test('a doctor without a profile gets null, not an error', () async {
      expect(await FakeServer().api.myDoctorProfile(), isNull);
    });

    test('a weekly plan is sent with Dhaka times as the doctor set them', () async {
      final server = FakeServer()..on('PUT /doctors/me/schedule', (request) => jsonDecode(request.body));
      final saved = await server.api.saveSchedule([ChamberDay(weekday: 6, opens: const ClockTime(16, 30), maxSerials: 25)]);
      final body = jsonDecode(server.requests.single.body) as Json;
      expect(body['days'], [
        {'weekday': 6, 'start_time': '16:30', 'max_serials': 25, 'minutes_per_patient': 10},
      ]);
      expect(saved.single.opens.label, '4:30 PM');
    });

    test('a serial day works out the turn from the patients ahead', () {
      final day = SerialDay.fromJson({
        'visit_date': '2030-01-05',
        'session_start': '2030-01-05T10:00:00Z',
        'max_serials': 30,
        'serials_left': 27,
        'minutes_per_patient': 10,
        'next_serial': 4,
      });
      expect(day.turn.difference(day.opens), const Duration(minutes: 30));
      expect(day.isFull, isFalse);
    });
  });

  group('screens', () {
    late FakeServer server;

    setUp(() {
      server = FakeServer();
      Api.instance = server.api;
    });

    testWidgets('a patient picks a day and takes the next serial', (tester) async {
      tall(tester);
      server
        ..on('GET /doctors/d1', (_) => doctorJson())
        ..on('GET /doctors/d1/days', (_) => [
              {
                'visit_date': '2030-01-05',
                'session_start': soon,
                'max_serials': 30,
                'serials_left': 29,
                'minutes_per_patient': 10,
                'next_serial': 2,
              },
              {
                'visit_date': '2030-01-06',
                'session_start': later,
                'max_serials': 30,
                'serials_left': 0,
                'minutes_per_patient': 10,
                'next_serial': 31,
              },
            ])
        ..on('POST /appointments', (_) => {'id': 'a1', 'status': 'pending_payment', 'deposit_bdt': 80, 'serial_no': 2})
        ..on('GET /billing/payment-info', (_) => {'pay_to_number': '019xxxxxxxx', 'deposit_percent': 10, 'patient_refund_percent': 50, 'refund_hours': 24});
      await tester.pumpWidget(app(const DoctorDetailScreen(doctorId: 'd1')));
      await tester.pumpAndSettle();

      expect(find.text('Dr. Ayesha Rahman'), findsOneWidget);
      expect(find.text('Choose a day'), findsWidgets);
      expect(find.text('Full'), findsOneWidget);
      await tester.tap(find.byKey(const Key('day-2030-01-06')));
      await tester.pumpAndSettle();
      expect(find.text('Serial 31'), findsNothing);

      await tester.tap(find.byKey(const Key('day-2030-01-05')));
      await tester.pumpAndSettle();
      expect(find.text('Serial 2'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Get serial 2'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Get serial'));
      await tester.pumpAndSettle();

      final booking = server.requests.singleWhere((r) => r.method == 'POST');
      expect(jsonDecode(booking.body), {'doctor_id': 'd1', 'visit_date': '2030-01-05'});

      // Taking a serial holds it and moves straight on to paying the deposit
      expect(find.text('Pay your deposit'), findsOneWidget);
      expect(find.text('019xxxxxxxx'), findsOneWidget);
      expect(find.text('৳80'), findsOneWidget);
    });

    testWidgets('a directory doctor cannot be booked in the app', (tester) async {
      server.on('GET /doctors/d1', (_) => doctorJson(source: 'directory'));
      await tester.pumpWidget(app(const DoctorDetailScreen(doctorId: 'd1')));
      await tester.pumpAndSettle();

      expect(find.text('Not yet verified'), findsOneWidget);
      expect(find.text('Contact the hospital to book'), findsOneWidget);
      expect(find.text('Choose a day'), findsNothing);
      expect(server.requests.any((r) => r.url.path.endsWith('/days')), isFalse);
    });

    testWidgets('the doctor list labels directory doctors', (tester) async {
      server.on('GET /doctors/search', (_) => {
            'items': [doctorJson(), doctorJson(source: 'directory')..['id'] = 'd2'],
            'page': 1,
            'total_pages': 1,
            'total': 2,
          });
      server.on('GET /specialties', (_) => []);
      await tester.pumpWidget(app(DoctorSearchScreen(onBooked: () {})));
      await tester.pumpAndSettle();

      expect(find.byType(DoctorCard), findsNWidgets(2));
      expect(find.text('Verified'), findsOneWidget);
      expect(find.text('Not yet verified'), findsOneWidget);
    });

    testWidgets('a patient searches doctors by name', (tester) async {
      final queries = <String?>[];
      server
        ..on('GET /doctors/search', (request) {
          queries.add(request.url.queryParameters['q']);
          return {'items': [doctorJson()], 'page': 1, 'total_pages': 1, 'total': 1};
        })
        ..on('GET /specialties', (_) => []);
      await tester.pumpWidget(app(DoctorSearchScreen(onBooked: () {})));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('doctor-query')), '  Rahman  ');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pumpAndSettle();

      expect(queries, [null, 'Rahman']);
    });

    testWidgets('a patient sees the doctor is on a break and messages the chamber', (tester) async {
      final back = DateTime.now().add(const Duration(hours: 1));
      server
        ..on('GET /appointments/me', (_) => [
              {
                'id': 'a1',
                'doctor_id': 'd1',
                'status': 'booked',
                'serial_no': 5,
                'visit_date': '2030-01-05',
                'session_start': soon,
                'start_time': soon,
                'chamber_status': 'on_break',
                'back_at': back.toUtc().toIso8601String(),
                'delay_minutes': 20,
                'doctor': {'full_name': 'Dr. A', 'specialties': [], 'has_desk': true},
              },
            ])
        ..on('GET /desk/unread', (_) => {'unread': 1})
        ..on('POST /desk/threads', (_) => {
              'id': 't1',
              'doctor_id': 'd1',
              'doctor_name': 'Dr. A',
              'patient_id': 'p1',
              'patient_name': 'Rima',
              'last_message_at': soon,
            })
        ..on('GET /desk/threads/t1/messages', (_) => [
              {'id': 'm1', 'thread_id': 't1', 'sender_role': 'notice', 'body': 'The doctor is on a break.', 'created_at': soon},
            ])
        ..on('POST /desk/threads/t1/messages', (_) => {
              'id': 'm2',
              'thread_id': 't1',
              'sender_role': 'patient',
              'sender_name': 'Rima',
              'body': 'Should I still come?',
              'created_at': soon,
            });
      await tester.pumpWidget(app(const AppointmentsScreen()));
      await tester.pumpAndSettle();
      expect(find.textContaining('The doctor is on a break, back about ${formatTime(back)}. Running 20 minutes late.'), findsOneWidget);

      await tester.tap(find.text('Message the chamber'));
      await tester.pumpAndSettle();
      expect(find.text('Chamber of Dr. A'), findsOneWidget);
      expect(find.textContaining('The doctor is on a break.'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Should I still come?');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(find.text('Should I still come?'), findsOneWidget);
      final sent = server.requests.lastWhere((r) => r.method == 'POST' && r.url.path == '/desk/threads/t1/messages');
      expect(jsonDecode(sent.body), {'body': 'Should I still come?'});
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('a partner doctor without an account has no chat button', (tester) async {
      server.on('GET /appointments/me', (_) => [
            {
              'id': 'a1',
              'doctor_id': 'd1',
              'status': 'booked',
              'serial_no': 5,
              'visit_date': '2030-01-05',
              'start_time': soon,
              'doctor': {'full_name': 'Dr. A', 'specialties': [], 'has_desk': false},
            },
          ]);
      await tester.pumpWidget(app(const AppointmentsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Message the chamber'), findsNothing);
    });

    testWidgets('an assistant runs the day: order, seen and status', (tester) async {
      tall(tester);
      final board = {
        'doctor_id': 'd1',
        'day': '2030-01-05',
        'sits': true,
        'closed': false,
        'status': 'in_chamber',
        'delay_minutes': 0,
        'session_start': soon,
        'now_serving': 1,
        'entries': [
          {'appointment_id': 'q1', 'serial_no': 1, 'status': 'booked', 'patient_id': 'p1', 'patient_name': 'Karim', 'ahead': 0},
          {'appointment_id': 'q2', 'serial_no': 2, 'status': 'booked', 'patient_id': 'p2', 'patient_name': 'Salma', 'ahead': 1},
        ],
      };
      server
        ..on('GET /chamber/d1/days/2030-01-05', (_) => board)
        ..on('POST /chamber/appointments/q2/move', (_) => board)
        ..on('POST /chamber/appointments/q1/complete', (_) => {})
        ..on('PUT /chamber/d1/days/2030-01-05/status', (_) => board);
      await tester.pumpWidget(app(TodayScreen(
        doctor: AssistedDoctor(doctorId: 'd1', fullName: 'Dr. A'),
        day: '2030-01-05',
        onDay: (_) {},
        poll: false,
      )));
      await tester.pumpAndSettle();
      expect(find.text('Serial 1'), findsOneWidget);
      expect(find.text('Salma'), findsOneWidget);

      await tester.tap(find.byTooltip('Move Salma up'));
      await tester.pumpAndSettle();
      final moved = server.requests.lastWhere((r) => r.url.path == '/chamber/appointments/q2/move');
      expect(jsonDecode(moved.body), {'direction': 'up'});

      await tester.tap(find.widgetWithText(FilledButton, 'Seen').first);
      await tester.pumpAndSettle();
      expect(server.requests.any((r) => r.url.path == '/chamber/appointments/q1/complete'), isTrue);

      await tester.tap(find.text('Update status'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Finished for today'));
      await tester.enterText(find.widgetWithText(TextField, 'Running late, minutes'), '15');
      await tester.tap(find.text('Save and tell patients'));
      await tester.pumpAndSettle();
      final status = server.requests.lastWhere((r) => r.method == 'PUT');
      expect(jsonDecode(status.body), {'status': 'done', 'back_at': null, 'delay_minutes': 15, 'note': null});
    });

    testWidgets('a break needs a return time before patients are told', (tester) async {
      tall(tester);
      server.on('GET /chamber/d1/days/2030-01-05', (_) => {
            'doctor_id': 'd1',
            'day': '2030-01-05',
            'sits': true,
            'closed': false,
            'status': 'in_chamber',
            'entries': [],
          });
      await tester.pumpWidget(app(TodayScreen(
        doctor: AssistedDoctor(doctorId: 'd1', fullName: 'Dr. A'),
        day: '2030-01-05',
        onDay: (_) {},
        poll: false,
      )));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Update status'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('On a break'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Save and tell patients'));
      await tester.pumpAndSettle();
      expect(find.text('Say when the doctor will be back.'), findsOneWidget);
      expect(server.requests.where((r) => r.method == 'PUT'), isEmpty);
    });

    testWidgets('the chamber sees a patient’s message and replies', (tester) async {
      server
        ..on('GET /desk/threads/t1/messages', (_) => [
              {'id': 'm1', 'thread_id': 't1', 'sender_role': 'patient', 'sender_name': 'Rima', 'body': 'Is the doctor in?', 'created_at': soon},
            ])
        ..on('POST /desk/threads/t1/messages', (_) => {
              'id': 'm2',
              'thread_id': 't1',
              'sender_role': 'assistant',
              'sender_name': 'Rahim',
              'body': 'Yes, from 4 PM.',
              'created_at': soon,
            });
      await tester.pumpWidget(app(const DeskChatScreen(threadId: 't1', title: 'Rima', asPatient: false, poll: false)));
      await tester.pumpAndSettle();
      expect(find.text('Is the doctor in?'), findsOneWidget);
      await tester.enterText(find.byType(TextField), 'Yes, from 4 PM.');
      await tester.tap(find.byTooltip('Send'));
      await tester.pumpAndSettle();
      expect(find.text('Yes, from 4 PM.'), findsOneWidget);
    });

    testWidgets('a patient sees which serial the doctor is on', (tester) async {
      server.on('GET /appointments/me', (_) => [
            {
              'id': 'a1',
              'status': 'booked',
              'serial_no': 5,
              'now_serving': 3,
              'visit_date': '2030-01-05',
              'session_start': soon,
              'start_time': soon,
              'doctor': {'full_name': 'Dr. A', 'specialties': []},
            },
          ]);
      await tester.pumpWidget(app(const AppointmentsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Serial 5'), findsOneWidget);
      expect(find.text('Now serving serial 3. 2 ahead of you.'), findsOneWidget);
    });

    testWidgets('once the chamber opens the doctor marks who came', (tester) async {
      final opened = DateTime.now().subtract(const Duration(hours: 1)).toUtc().toIso8601String();
      server
        ..on('GET /appointments/me', (_) => [
              {
                'id': 'a1',
                'patient_id': 'p1',
                'status': 'booked',
                'serial_no': 1,
                'session_start': opened,
                'start_time': opened,
                'patient': {'full_name': 'Rima'},
              },
            ])
        ..on('POST /appointments/a1/no-show', (_) => {});
      await tester.pumpWidget(app(const AppointmentsScreen(forDoctor: true)));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(FilledButton, 'Seen'), findsOneWidget);
      expect(find.widgetWithText(OutlinedButton, 'Cancel'), findsNothing);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Didn’t come'));
      await tester.pumpAndSettle();
      expect(server.requests.any((r) => r.method == 'POST' && r.url.path == '/appointments/a1/no-show'), isTrue);
    });

    testWidgets('a patient cancels an upcoming appointment', (tester) async {
      server
        ..on('GET /appointments/me', (_) => [
              {'id': 'a1', 'status': 'booked', 'start_time': soon, 'doctor': {'full_name': 'Dr. A', 'city': 'Dhaka', 'specialties': []}},
            ])
        ..on('POST /appointments/a1/cancel', (_) => {});
      await tester.pumpWidget(app(const AppointmentsScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Upcoming'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Cancel'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel appointment'));
      await tester.pumpAndSettle();

      expect(server.requests.where((r) => r.url.path == '/appointments/a1/cancel'), hasLength(1));
    });

    testWidgets('a failed load can be retried', (tester) async {
      var calls = 0;
      server.on('GET /appointments/me', (_) => ++calls == 1 ? http.Response('{}', 500) : []);
      await tester.pumpWidget(app(const AppointmentsScreen()));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('No appointments yet'), findsOneWidget);
    });

    testWidgets('the Google button draws its mark and label', (tester) async {
      await tester.pumpWidget(app(const Scaffold(body: Center(child: GoogleButton()))));
      expect(find.text('Continue with Google'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a patient sends the transaction ID for a held appointment', (tester) async {
      tester.view.physicalSize = const Size(1080, 3000);
      addTearDown(tester.view.reset);
      server
        ..on('GET /billing/payment-info', (_) => {'pay_to_number': '019xxxxxxxx', 'deposit_percent': 10, 'patient_refund_percent': 50, 'refund_hours': 24})
        ..on('POST /appointments/a1/payment', (_) => {'id': 'a1', 'status': 'pending_payment'});
      final held = Appointment.fromJson({'id': 'a1', 'status': 'pending_payment', 'deposit_bdt': 150, 'start_time': soon});
      await tester.pumpWidget(app(PayDepositScreen(appointment: held)));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Nagad'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Your Nagad number'), '01812 345678');
      await tester.enterText(find.widgetWithText(TextFormField, 'Transaction ID'), '8n7a 6d5ekl');
      await tester.ensureVisible(find.text('Send for checking'));
      await tester.tap(find.text('Send for checking'));
      await tester.pumpAndSettle();

      final sent = jsonDecode(server.requests.singleWhere((r) => r.method == 'POST').body);
      expect(sent, {'method': 'nagad', 'sender_number': '01812345678', 'transaction_id': '8N7A6D5EKL'});
    });

    testWidgets('a bad transaction ID is refused before it is sent', (tester) async {
      tester.view.physicalSize = const Size(1080, 3000);
      addTearDown(tester.view.reset);
      server.on('GET /billing/payment-info', (_) => {'pay_to_number': '019xxxxxxxx'});
      final held = Appointment.fromJson({'id': 'a1', 'status': 'pending_payment', 'deposit_bdt': 150});
      await tester.pumpWidget(app(PayDepositScreen(appointment: held)));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextFormField, 'Your bKash number'), '01712345678');
      await tester.enterText(find.widgetWithText(TextFormField, 'Transaction ID'), 'ab');
      await tester.ensureVisible(find.text('Send for checking'));
      await tester.tap(find.text('Send for checking'));
      await tester.pumpAndSettle();
      expect(find.text('Enter the ID exactly as your app shows it'), findsOneWidget);
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('a held appointment asks for its deposit', (tester) async {
      server.on('GET /appointments/me', (_) => [
            {'id': 'a1', 'status': 'pending_payment', 'deposit_bdt': 150, 'start_time': soon, 'hold_expires_at': soon, 'doctor': {'full_name': 'Dr. A', 'specialties': []}},
            {'id': 'a2', 'status': 'cancelled', 'start_time': soon, 'doctor': {'full_name': 'Dr. B', 'specialties': []},
             'payment': {'id': 'p', 'amount_bdt': 150, 'method': 'nagad', 'transaction_id': 'X', 'status': 'verified', 'refund_bdt': 75, 'refund_due_by': soon}},
          ]);
      await tester.pumpWidget(app(const AppointmentsScreen()));
      await tester.pumpAndSettle();
      expect(find.text('Waiting for deposit'), findsOneWidget);
      expect(find.text('Pay deposit'), findsOneWidget);
      expect(find.textContaining('৳75 will be refunded'), findsOneWidget);
    });

    testWidgets('a patient opens a record from their doctor', (tester) async {
      tall(tester);
      server.on('GET /records/r1', (_) => recordJson());
      await tester.pumpWidget(app(const RecordDetailScreen(recordId: 'r1')));
      await tester.pumpAndSettle();

      expect(find.text('Dr. Ayesha Rahman'), findsOneWidget);
      expect(find.text('Napa 500 mg'), findsOneWidget);
      expect(find.text('1 tablet · 1+0+1 · 5 days'), findsOneWidget);
      expect(find.text('CBC'), findsOneWidget);
      expect(find.text('Private note'), findsNothing);
      expect(find.byKey(const Key('report-camera')), findsOneWidget);
    });

    testWidgets('a doctor writes a prescription and sends it', (tester) async {
      tall(tester);
      server
        ..on('POST /records', (request) => {...recordJson(), 'id': 'new1', 'status': 'draft', 'sent_at': null})
        ..on('POST /records/new1/send', (_) => recordJson());
      await tester.pumpWidget(app(RecordEditorScreen(patient: patientDetail(), appointmentId: 'a1')));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('medicine-name-0')), 'Napa 500 mg');
      await tester.enterText(find.byKey(const Key('medicine-frequency-0')), '1+0+1');
      await tester.tap(find.widgetWithText(ActionChip, 'CBC'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Send to patient'));
      await tester.pumpAndSettle();
      expect(find.text('Send this to Rima Akter?'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Send'));
      await tester.pumpAndSettle();

      final created = jsonDecode(server.requests.firstWhere((r) => r.url.path == '/records').body) as Json;
      expect(created['patient_id'], 'p1');
      expect(created['appointment_id'], 'a1');
      expect(created['medicines'], [
        {'name': 'Napa 500 mg', 'dose': '', 'frequency': '1+0+1', 'duration': '', 'instructions': ''},
      ]);
      expect(created['tests'], [
        {'name': 'CBC', 'note': ''},
      ]);
      expect(server.requests.any((r) => r.url.path == '/records/new1/send'), isTrue);
    });

    testWidgets('a medicine with no name is not saved', (tester) async {
      tall(tester);
      await tester.pumpWidget(app(RecordEditorScreen(patient: patientDetail())));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('medicine-frequency-0')), '1+0+1');
      await tester.tap(find.widgetWithText(OutlinedButton, 'Save draft'));
      await tester.pumpAndSettle();

      expect(find.textContaining('Give every medicine a name'), findsOneWidget);
      expect(server.requests.where((r) => r.method == 'POST'), isEmpty);
    });

    testWidgets('the logo keeps its size inside a full width list', (tester) async {
      await tester.pumpWidget(app(Scaffold(body: ListView(children: const [LogoMark(size: 56), Text('Before you chat')]))));
      expect(tester.getSize(find.byType(CustomPaint).last), const Size(56, 56));
      expect(tester.getTopLeft(find.text('Before you chat')).dy, greaterThanOrEqualTo(56));
    });

    testWidgets('the logo draws', (tester) async {
      await tester.pumpWidget(app(const Scaffold(body: Center(child: LogoMark(size: 64)))));
      expect(find.byType(LogoMark), findsOneWidget);
    });
  });
}
