import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import 'models.dart';

/// A request that failed. `message` is safe to show.
class ApiError implements Exception {
  ApiError(this.status, this.message);

  final int status;
  final String message;

  @override
  String toString() => message;
}

/// The MediMatch API. The signed-in user's Supabase token goes with every request.
class Api {
  Api({http.Client? client, String? Function()? token})
      : _http = client ?? http.Client(),
        _token = token ?? (() => Supabase.instance.client.auth.currentSession?.accessToken);

  static Api instance = Api();

  final http.Client _http;
  final String? Function() _token;

  Future<dynamic> _send(String method, String path, {Object? body, Map<String, String>? query}) async {
    final uri = Uri.parse('${Config.apiBaseUrl}$path').replace(
      queryParameters: query == null || query.isEmpty ? null : query,
    );
    final token = _token();
    final request = http.Request(method, uri)
      ..headers.addAll({
        if (token != null) 'Authorization': 'Bearer $token',
        if (body != null) 'Content-Type': 'application/json',
        // ngrok's free plan can answer with a warning page instead, unless this is sent
        'ngrok-skip-browser-warning': '1',
      });
    if (body != null) request.body = jsonEncode(body);

    final http.Response response;
    try {
      // The assistant runs on a local model, so a reply can take a while
      final streamed = await _http.send(request).timeout(const Duration(seconds: 150));
      response = await http.Response.fromStream(streamed);
    } catch (_) {
      throw ApiError(0, "Can't reach MediMatch. Check your connection and try again.");
    }

    final text = utf8.decode(response.bodyBytes);
    Object? data;
    try {
      data = text.isEmpty ? null : jsonDecode(text);
    } on FormatException {
      data = null;
    }
    if (response.statusCode >= 400) throw ApiError(response.statusCode, _detail(data, response.statusCode));
    return data;
  }

  static String _detail(Object? body, int status) {
    final detail = body is Map ? body['detail'] : null;
    if (detail is String) return detail;
    if (detail is List && detail.isNotEmpty && detail.first is Map) {
      final message = (detail.first as Map)['msg'];
      if (message is String) return message;
    }
    return 'Something went wrong (error $status). Please try again.';
  }

  // Account

  Future<void> register({
    required bool asDoctor,
    required String email,
    required String password,
    required String fullName,
    String? phone,
  }) =>
      _send('POST', asDoctor ? '/auth/register-doctor' : '/auth/register-patient', body: {
        'email': email,
        'password': password,
        'full_name': fullName,
        if (phone != null && phone.isNotEmpty) 'phone': phone,
      });

  /// Makes a brand-new Google sign up a doctor account, waiting for an admin's review.
  Future<void> becomeDoctor() => _send('POST', '/auth/become-doctor');

  Future<UserProfile> me() async => UserProfile.fromJson(await _send('GET', '/me') as Json);

  Future<UserProfile> updateMe({String? fullName, String? phone, bool? aiConsent}) async =>
      UserProfile.fromJson(await _send('PATCH', '/me', body: {
        'full_name': ?fullName,
        'phone': ?phone,
        'ai_consent': ?aiConsent,
      }) as Json);

  Future<void> deleteChatHistory() => _send('DELETE', '/me/conversations');

  // Assistant

  Future<List<Conversation>> conversations() async => (await _send('GET', '/chat/conversations') as List)
      .map((item) => Conversation.fromJson(item as Json))
      .toList();

  Future<Conversation> newConversation() async => Conversation.fromJson(
      await _send('POST', '/chat/conversations', body: {'title': 'Symptom Consultation'}) as Json);

  Future<List<ChatMessage>> messages(String conversationId) async {
    final detail = await _send('GET', '/chat/conversations/$conversationId') as Json;
    return (detail['messages'] as List).map((item) => ChatMessage.fromJson(item as Json)).toList();
  }

  Future<ChatReply> send(String conversationId, String content) async => ChatReply.fromJson(
      await _send('POST', '/chat/conversations/$conversationId/messages', body: {'content': content})
          as Json);

  // Doctors

  Future<List<Specialty>> specialties() async => (await _send('GET', '/specialties') as List)
      .map((item) => Specialty.fromJson(item as Json))
      .toList();

  Future<DoctorPage> searchDoctors({String? query, String? specialty, String? city, int page = 1}) async =>
      DoctorPage.fromJson(await _send('GET', '/doctors/search', query: {
        if (query != null && query.isNotEmpty) 'q': query,
        if (specialty != null && specialty.isNotEmpty) 'specialty': specialty,
        if (city != null && city.isNotEmpty) 'city': city,
        'page': '$page',
        'page_size': '20',
      }) as Json);

  Future<Doctor> doctor(String id) async => Doctor.fromJson(await _send('GET', '/doctors/$id') as Json);

  Future<List<Slot>> doctorSlots(String id) async => (await _send('GET', '/doctors/$id/slots') as List)
      .map((item) => Slot.fromJson(item as Json))
      .toList();

  // Appointments

  /// Holds the time. It is confirmed once the deposit is paid and checked.
  Future<Appointment> book(String slotId) async =>
      Appointment.fromJson(await _send('POST', '/appointments', body: {'slot_id': slotId}) as Json);

  Future<PaymentInfo> paymentInfo() async =>
      PaymentInfo.fromJson(await _send('GET', '/billing/payment-info') as Json);

  Future<Appointment> payDeposit(
    String appointmentId, {
    required String method,
    required String senderNumber,
    required String transactionId,
  }) async =>
      Appointment.fromJson(await _send('POST', '/appointments/$appointmentId/payment', body: {
        'method': method,
        'sender_number': senderNumber.replaceAll(RegExp(r'[\s-]'), ''),
        'transaction_id': transactionId.replaceAll(' ', '').toUpperCase(),
      }) as Json);

  Future<List<Appointment>> myAppointments() async => (await _send('GET', '/appointments/me') as List)
      .map((item) => Appointment.fromJson(item as Json))
      .toList();

  Future<void> cancelAppointment(String id, {String? reason}) =>
      _send('POST', '/appointments/$id/cancel', body: {'reason': reason});

  Future<void> completeAppointment(String id) => _send('POST', '/appointments/$id/complete');

  // A doctor's own practice

  /// Null until the doctor has filled in a profile.
  Future<Doctor?> myDoctorProfile() async {
    try {
      return Doctor.fromJson(await _send('GET', '/doctors/me/profile') as Json);
    } on ApiError catch (error) {
      if (error.status == 404) return null;
      rethrow;
    }
  }

  Future<Doctor> saveDoctorProfile(Json profile, {required bool exists}) async =>
      Doctor.fromJson(await _send(exists ? 'PUT' : 'POST', '/doctors/me/profile', body: profile) as Json);

  Future<List<Slot>> mySlots() async => (await _send('GET', '/doctors/me/slots') as List)
      .map((item) => Slot.fromJson(item as Json))
      .toList();

  Future<void> addSlot(DateTime start, DateTime end) => _send('POST', '/doctors/me/slots', body: {
        'start_time': start.toUtc().toIso8601String(),
        'end_time': end.toUtc().toIso8601String(),
      });

  Future<void> deleteSlot(String id) => _send('DELETE', '/doctors/me/slots/$id');

  // Records between a doctor and a patient

  Future<List<MedicalRecord>> myRecords() async => (await _send('GET', '/records/me') as List)
      .map((item) => MedicalRecord.fromJson(item as Json))
      .toList();

  Future<int> unreadRecords() async => (await _send('GET', '/records/me/unread') as Json)['unread'] as int? ?? 0;

  /// A patient opening a record marks it read.
  Future<MedicalRecord> record(String id) async => MedicalRecord.fromJson(await _send('GET', '/records/$id') as Json);

  Future<MedicalRecord> saveRecord({
    String? id,
    required String patientId,
    String? appointmentId,
    required String diagnosis,
    required List<Medicine> medicines,
    required List<LabTest> tests,
    required String advice,
    DateTime? followUp,
    required String privateNote,
  }) async {
    final body = {
      'diagnosis': diagnosis,
      'medicines': medicines.map((m) => m.toJson()).toList(),
      'tests': tests.map((t) => t.toJson()).toList(),
      'advice': advice,
      'follow_up_date': followUp == null
          ? null
          : '${followUp.year.toString().padLeft(4, '0')}-${followUp.month.toString().padLeft(2, '0')}-${followUp.day.toString().padLeft(2, '0')}',
      'private_note': privateNote,
    };
    final json = id == null
        ? await _send('POST', '/records', body: {...body, 'patient_id': patientId, 'appointment_id': appointmentId})
        : await _send('PUT', '/records/$id', body: body);
    return MedicalRecord.fromJson(json as Json);
  }

  Future<MedicalRecord> sendRecord(String id) async =>
      MedicalRecord.fromJson(await _send('POST', '/records/$id/send') as Json);

  Future<MedicalRecord> correctRecord(String id) async =>
      MedicalRecord.fromJson(await _send('POST', '/records/$id/correct') as Json);

  Future<void> deleteRecord(String id) => _send('DELETE', '/records/$id');

  Future<String> reportUrl(String reportId) async =>
      (await _send('GET', '/records/reports/$reportId/url') as Json)['url'] as String;

  /// Sends a photo or PDF of a test result to the doctor who wrote the record.
  Future<void> uploadReport(String recordId, {required List<int> bytes, required String fileName, String? note}) async {
    final request = http.MultipartRequest('POST', Uri.parse('${Config.apiBaseUrl}/records/$recordId/reports'));
    final token = _token();
    request.headers.addAll({
      if (token != null) 'Authorization': 'Bearer $token',
      'ngrok-skip-browser-warning': '1',
    });
    request.files.add(http.MultipartFile.fromBytes('file', bytes, filename: fileName));
    if (note != null && note.trim().isNotEmpty) request.fields['note'] = note.trim();

    final http.Response response;
    try {
      response = await http.Response.fromStream(await _http.send(request).timeout(const Duration(seconds: 120)));
    } catch (_) {
      throw ApiError(0, "Can't reach MediMatch. Check your connection and try again.");
    }
    if (response.statusCode >= 400) {
      Object? data;
      try {
        data = jsonDecode(utf8.decode(response.bodyBytes));
      } on FormatException {
        data = null;
      }
      throw ApiError(response.statusCode, _detail(data, response.statusCode));
    }
  }

  Future<List<PatientSummary>> myPatients() async => (await _send('GET', '/doctors/me/patients') as List)
      .map((item) => PatientSummary.fromJson(item as Json))
      .toList();

  Future<PatientDetail> patient(String id) async =>
      PatientDetail.fromJson(await _send('GET', '/doctors/me/patients/$id') as Json);
}
