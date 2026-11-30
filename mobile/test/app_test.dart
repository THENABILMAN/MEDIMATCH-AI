import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';
import 'package:medimatch/api/api.dart';
import 'package:medimatch/api/models.dart';
import 'package:medimatch/auth/auth_screens.dart';
import 'package:medimatch/patient/appointments_screen.dart';
import 'package:medimatch/patient/doctor_detail_screen.dart';
import 'package:medimatch/patient/doctor_search_screen.dart';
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
        () => server.api.book('slot'),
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

    test('new slots are sent in UTC', () async {
      final server = FakeServer()..on('POST /doctors/me/slots', (_) => {});
      final start = DateTime(2030, 1, 2, 17);
      await server.api.addSlot(start, start.add(const Duration(minutes: 30)));
      final body = jsonDecode(server.requests.single.body) as Json;
      expect(body['start_time'], endsWith('Z'));
    });
  });

  group('screens', () {
    late FakeServer server;

    setUp(() {
      server = FakeServer();
      Api.instance = server.api;
    });

    testWidgets('a patient picks a time and books it', (tester) async {
      server
        ..on('GET /doctors/d1', (_) => doctorJson())
        ..on('GET /doctors/d1/slots', (_) => [
              {'id': 'slot1', 'start_time': soon, 'end_time': later, 'is_booked': false},
            ])
        ..on('POST /appointments', (_) => {'id': 'a1'});
      await tester.pumpWidget(app(const DoctorDetailScreen(doctorId: 'd1')));
      await tester.pumpAndSettle();

      expect(find.text('Dr. Ayesha Rahman'), findsOneWidget);
      expect(find.text('Choose a time'), findsWidgets);
      await tester.tap(find.byType(ChoiceChip));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Book '));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Book'));
      await tester.pumpAndSettle();

      final booking = server.requests.singleWhere((r) => r.method == 'POST');
      expect(jsonDecode(booking.body), {'slot_id': 'slot1'});
    });

    testWidgets('a directory doctor cannot be booked in the app', (tester) async {
      server.on('GET /doctors/d1', (_) => doctorJson(source: 'directory'));
      await tester.pumpWidget(app(const DoctorDetailScreen(doctorId: 'd1')));
      await tester.pumpAndSettle();

      expect(find.text('Not yet verified'), findsOneWidget);
      expect(find.text('Contact the hospital to book'), findsOneWidget);
      expect(find.text('Choose a time'), findsNothing);
      expect(server.requests.any((r) => r.url.path.endsWith('/slots')), isFalse);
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

    testWidgets('the logo draws', (tester) async {
      await tester.pumpWidget(app(const Scaffold(body: Center(child: LogoMark(size: 64)))));
      expect(find.byType(LogoMark), findsOneWidget);
    });
  });
}
