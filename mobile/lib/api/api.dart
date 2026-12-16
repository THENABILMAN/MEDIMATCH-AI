import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart' show kIsWeb;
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

/// The Chikitsync API. The signed-in user's Supabase token goes with every request.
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
    final request = http.Request(method, uri);
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);
    }
    return _deliver(request);
  }

  /// Sends one file, with any form fields that go with it.
  Future<dynamic> _upload(String path, List<int> bytes, String fileName, {Map<String, String> fields = const {}}) =>
      _deliver(
        http.MultipartRequest('POST', Uri.parse('${Config.apiBaseUrl}$path'))
          ..files.add(http.MultipartFile.fromBytes('file', bytes, filename: fileName))
          ..fields.addAll(fields),
      );

  Future<dynamic> _deliver(http.BaseRequest request) async {
    final token = _token();
    request.headers.addAll({
      if (token != null) 'Authorization': 'Bearer $token',
      // ngrok's free plan can answer with a warning page instead, unless this is sent.
      // A browser asks the API's permission for extra headers first, and is refused
      if (!kIsWeb) 'ngrok-skip-browser-warning': '1',
    });

    final http.Response response;
    try {
      // The assistant runs on a local model, so a reply can take a while
      final streamed = await _http.send(request).timeout(const Duration(seconds: 150));
      response = await http.Response.fromStream(streamed);
    } catch (_) {
      throw ApiError(0, "Can't reach Chikitsync. Check your connection and try again.");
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

  Future<ChatHistory> history(String conversationId) async =>
      ChatHistory.fromJson(await _send('GET', '/chat/conversations/$conversationId') as Json);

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

  /// The coming days patients can take a serial with this doctor.
  Future<List<SerialDay>> doctorDays(String id) async => (await _send('GET', '/doctors/$id/days') as List)
      .map((item) => SerialDay.fromJson(item as Json))
      .toList();

  // Appointments

  /// Takes the next serial on a chamber day. It is confirmed once the deposit is paid and checked.
  Future<Appointment> book(String doctorId, String visitDate) async => Appointment.fromJson(
      await _send('POST', '/appointments', body: {'doctor_id': doctorId, 'visit_date': visitDate}) as Json);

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

  /// The patient did not come. The deposit is kept.
  Future<void> markNoShow(String id) => _send('POST', '/appointments/$id/no-show');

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

  Future<List<ChamberDay>> mySchedule() async =>
      ((await _send('GET', '/doctors/me/schedule') as Json)['days'] as List)
          .map((item) => ChamberDay.fromJson(item as Json))
          .toList();

  Future<List<ChamberDay>> saveSchedule(List<ChamberDay> days) async =>
      ((await _send('PUT', '/doctors/me/schedule', body: {'days': days.map((d) => d.toJson()).toList()}) as Json)['days']
              as List)
          .map((item) => ChamberDay.fromJson(item as Json))
          .toList();

  Future<List<Closure>> myClosures() async => (await _send('GET', '/doctors/me/closures') as List)
      .map((item) => Closure.fromJson(item as Json))
      .toList();

  /// Closing a date cancels everyone's serials that day, with their whole deposit refunded.
  Future<void> closeDate(String day, {String? reason}) =>
      _send('POST', '/doctors/me/closures', body: {'closed_on': day, if (reason != null && reason.isNotEmpty) 'reason': reason});

  Future<void> reopenDate(String day) => _send('DELETE', '/doctors/me/closures/$day');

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
  Future<void> uploadReport(String recordId, {required List<int> bytes, required String fileName, String? note}) =>
      _upload('/records/$recordId/reports', bytes, fileName,
          fields: {if (note != null && note.trim().isNotEmpty) 'note': note.trim()});

  // Medicines

  /// The medicines are read on our own computer, which takes about 20 seconds.
  Future<PrescriptionRead> uploadPrescription({required List<int> bytes, required String fileName}) async =>
      PrescriptionRead.fromJson(await _upload('/prescriptions', bytes, fileName) as Json);

  /// A link to the photo that works for a few minutes, for the patient and the pharmacy they ordered from.
  Future<String> prescriptionUrl(String id) async =>
      (await _send('GET', '/prescriptions/$id/url') as Json)['url'] as String;

  /// The medicines a Chikitsync doctor sent, matched to what the pharmacy sells.
  Future<List<ReadLine>> recordMedicines(String recordId) async =>
      (await _send('GET', '/prescriptions/from-record/$recordId') as List)
          .map((item) => ReadLine.fromJson(item as Json))
          .toList();

  Future<List<PharmacyMedicine>> searchMedicines(String search) async =>
      _medicines(await _send('GET', '/medicines', query: {'search': search}));

  /// Other brands with the same generic, strength and form.
  Future<List<PharmacyMedicine>> otherBrands(String medicineId) async =>
      _medicines(await _send('GET', '/medicines/$medicineId/alternatives'));

  static List<PharmacyMedicine> _medicines(dynamic list) =>
      (list as List).map((item) => PharmacyMedicine.fromJson(item as Json)).toList();

  Future<Cart> cart() async => Cart.fromJson(await _send('GET', '/cart') as Json);

  /// Adds medicines, with the prescription photo or record they come from.
  Future<Cart> addToCart(Map<String, int> quantities, {String? prescriptionId, String? recordId}) async =>
      Cart.fromJson(await _send('POST', '/cart/items', body: {
        'items': [
          for (final MapEntry(key: id, value: quantity) in quantities.entries)
            {'medicine_id': id, 'quantity': quantity, 'prescription_id': ?prescriptionId, 'record_id': ?recordId},
        ],
      }) as Json);

  Future<Cart> setQuantity(String medicineId, int quantity) async =>
      Cart.fromJson(await _send('PATCH', '/cart/items/$medicineId', body: {'quantity': quantity}) as Json);

  Future<Cart> swapBrand(String medicineId, String otherId) async =>
      Cart.fromJson(await _send('PATCH', '/cart/items/$medicineId', body: {'swap_to': otherId}) as Json);

  Future<Cart> removeFromCart(String medicineId) async =>
      Cart.fromJson(await _send('DELETE', '/cart/items/$medicineId') as Json);

  Future<List<DeliveryRegion>> deliveryAreas() async => (await _send('GET', '/medicines/delivery-areas') as List)
      .map((item) => DeliveryRegion.fromJson(item as Json))
      .toList();

  Future<CouponOffer> checkCoupon(String code) async =>
      CouponOffer.fromJson(await _send('POST', '/cart/coupon', body: {'code': code}) as Json);

  /// Fills the cart with an earlier order's medicines. Nothing is ordered by this.
  Future<void> repeatOrder(String id) => _send('POST', '/orders/$id/repeat');

  Future<void> stopMonthly(String id) => _send('POST', '/orders/$id/stop-monthly');

  /// [expectedTotal] is what the patient was shown. The server refuses the order if it has changed.
  Future<MedicineOrder> placeOrder({
    required String name,
    required String phone,
    required String region,
    required String district,
    required String area,
    required String address,
    required String note,
    required bool monthly,
    String? couponCode,
    required int expectedTotal,
    ({String method, String senderNumber, String transactionId})? payment,
  }) async =>
      MedicineOrder.fromJson(await _send('POST', '/orders', body: {
        'recipient_name': name,
        'phone': phone,
        'region': region,
        'district': district,
        'area': area,
        'address': address,
        'note': note,
        'monthly': monthly,
        'coupon_code': couponCode,
        'expected_total_bdt': expectedTotal,
        'payment': payment == null
            ? null
            : {
                'method': payment.method,
                'sender_number': payment.senderNumber,
                'transaction_id': payment.transactionId,
              },
      }) as Json);

  Future<List<MedicineOrder>> myOrders() async => _orders(await _send('GET', '/orders/me'));

  static List<MedicineOrder> _orders(dynamic list) =>
      (list as List).map((item) => MedicineOrder.fromJson(item as Json)).toList();

  Future<MedicineOrder> order(String id) async =>
      MedicineOrder.fromJson(await _send('GET', '/orders/$id') as Json);

  Future<void> cancelOrder(String id) => _send('POST', '/orders/$id/cancel', body: {'reason': ''});

  // The pharmacy's own side

  Future<Pharmacy> myPharmacy() async => Pharmacy.fromJson(await _send('GET', '/pharmacy/me') as Json);

  Future<Pharmacy> savePharmacy({
    required bool isOpen,
    required int deliveryFee,
    required int deliveryFeeOutside,
    required String address,
    required String phone,
    required String paymentNumber,
  }) async =>
      Pharmacy.fromJson(await _send('PUT', '/pharmacy/me', body: {
        'is_open': isOpen,
        'delivery_fee_bdt': deliveryFee,
        'delivery_fee_outside_bdt': deliveryFeeOutside,
        'address': address,
        'phone': phone,
        'payment_number': paymentNumber,
      }) as Json);

  /// [view] is new, active, refunds or done.
  Future<List<MedicineOrder>> pharmacyOrders(String view) async =>
      _orders(await _send('GET', '/pharmacy/orders', query: {'view': view}));

  Future<int> waitingOrders() async =>
      (await _send('GET', '/pharmacy/orders/waiting') as Json)['waiting'] as int? ?? 0;

  Future<MedicineOrder> pharmacyOrder(String id) async =>
      MedicineOrder.fromJson(await _send('GET', '/pharmacy/orders/$id') as Json);

  /// [step] is accept, pack, send or deliver.
  Future<void> stepOrder(String id, String step) => _send('POST', '/pharmacy/orders/$id/$step');

  Future<void> rejectOrder(String id, {required String reason, required bool moneyReceived}) =>
      _send('POST', '/pharmacy/orders/$id/reject', body: {'reason': reason, 'money_received': moneyReceived});

  /// A null [transactionId] says the patient's money never arrived, so nothing is owed.
  Future<void> refundOrder(String id, {String? transactionId}) => _send('POST', '/pharmacy/orders/$id/refund',
      body: transactionId == null ? {'never_received': true} : {'transaction_id': transactionId});

  Future<MedicinePage> pharmacyMedicines({String search = '', int offset = 0}) async =>
      MedicinePage.fromJson(await _send('GET', '/pharmacy/medicines', query: {
        if (search.isNotEmpty) 'search': search,
        'limit': '30',
        'offset': '$offset',
      }) as Json);

  Future<PharmacyMedicine> saveMedicine(String id, {required double price, required bool inStock}) async =>
      PharmacyMedicine.fromJson(await _send('PUT', '/pharmacy/medicines/$id',
          body: {'price_bdt': price, 'in_stock': inStock}) as Json);

  // Chamber assistants

  /// Links any invites a doctor sent to this account's Gmail. Returns the role afterwards.
  Future<String> claimInvites() async => (await _send('POST', '/assistant/claim') as Json)['role'] as String;

  Future<List<AssistedDoctor>> assistedDoctors() async => (await _send('GET', '/assistant/doctors') as List)
      .map((item) => AssistedDoctor.fromJson(item as Json))
      .toList();

  Future<DayBoard> dayBoard(String doctorId, String day) async =>
      DayBoard.fromJson(await _send('GET', '/chamber/$doctorId/days/$day') as Json);

  /// Sets the doctor's status for the day. Waiting patients are told.
  Future<DayBoard> setChamberStatus(
    String doctorId,
    String day, {
    required String status,
    DateTime? backAt,
    int delayMinutes = 0,
    String? note,
  }) async =>
      DayBoard.fromJson(await _send('PUT', '/chamber/$doctorId/days/$day/status', body: {
        'status': status,
        'back_at': backAt?.toUtc().toIso8601String(),
        'delay_minutes': delayMinutes,
        'note': (note == null || note.trim().isEmpty) ? null : note.trim(),
      }) as Json);

  Future<void> moveSerial(String appointmentId, String direction) =>
      _send('POST', '/chamber/appointments/$appointmentId/move', body: {'direction': direction});

  Future<void> rescheduleSerial(String appointmentId, String visitDate) =>
      _send('POST', '/chamber/appointments/$appointmentId/reschedule', body: {'visit_date': visitDate});

  /// complete, no-show or cancel, for the chamber
  Future<void> chamberAction(String appointmentId, String action) =>
      _send('POST', '/chamber/appointments/$appointmentId/$action');

  Future<List<SerialDay>> chamberDays(String doctorId) async =>
      (await _send('GET', '/chamber/$doctorId/serial-days') as List)
          .map((item) => SerialDay.fromJson(item as Json))
          .toList();

  Future<void> closeChamberDay(String doctorId, String day, {String? reason}) => _send(
      'POST', '/chamber/$doctorId/closures',
      body: {'closed_on': day, if (reason != null && reason.isNotEmpty) 'reason': reason});

  // Chat with the chamber

  Future<List<DeskThread>> deskThreads() async => (await _send('GET', '/desk/threads') as List)
      .map((item) => DeskThread.fromJson(item as Json))
      .toList();

  Future<int> deskUnread() async => (await _send('GET', '/desk/unread') as Json)['unread'] as int? ?? 0;

  Future<DeskThread> openDeskThread(String doctorId) async =>
      DeskThread.fromJson(await _send('POST', '/desk/threads', body: {'doctor_id': doctorId}) as Json);

  Future<List<DeskThread>> deskInbox(String doctorId) async => (await _send('GET', '/desk/inbox/$doctorId') as List)
      .map((item) => DeskThread.fromJson(item as Json))
      .toList();

  Future<List<DeskMessage>> deskMessages(String threadId) async =>
      (await _send('GET', '/desk/threads/$threadId/messages') as List)
          .map((item) => DeskMessage.fromJson(item as Json))
          .toList();

  Future<DeskMessage> sendDeskMessage(String threadId, String body) async =>
      DeskMessage.fromJson(await _send('POST', '/desk/threads/$threadId/messages', body: {'body': body}) as Json);

  Future<List<PatientSummary>> myPatients() async => (await _send('GET', '/doctors/me/patients') as List)
      .map((item) => PatientSummary.fromJson(item as Json))
      .toList();

  Future<PatientDetail> patient(String id) async =>
      PatientDetail.fromJson(await _send('GET', '/doctors/me/patients/$id') as Json);
}
