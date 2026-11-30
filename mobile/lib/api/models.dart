/// Shapes returned by the MediMatch API. Unknown values stay null, never zero.
library;

typedef Json = Map<String, dynamic>;

DateTime? _date(Object? value) => value is String ? DateTime.tryParse(value)?.toLocal() : null;

double? _number(Object? value) => value is num ? value.toDouble() : null;

List<String> _strings(Object? value) =>
    value is List ? value.map((item) => item.toString()).toList() : const [];

class Specialty {
  Specialty({required this.id, required this.name, this.description});

  factory Specialty.fromJson(Json json) => Specialty(
        id: json['id'].toString(),
        name: json['name'] as String? ?? '',
        description: json['description'] as String?,
      );

  final String id;
  final String name;
  final String? description;
}

class UserProfile {
  UserProfile({
    required this.id,
    required this.role,
    required this.fullName,
    this.email,
    this.phone,
    this.aiConsentAt,
  });

  factory UserProfile.fromJson(Json json) => UserProfile(
        id: json['id'].toString(),
        role: json['role'] as String? ?? 'patient',
        fullName: json['full_name'] as String? ?? '',
        email: json['email'] as String?,
        phone: json['phone'] as String?,
        aiConsentAt: _date(json['ai_consent_at']),
      );

  final String id;
  final String role;
  final String fullName;
  final String? email;
  final String? phone;
  final DateTime? aiConsentAt;
}

class Doctor {
  Doctor({
    required this.id,
    required this.fullName,
    required this.verificationStatus,
    required this.specialties,
    required this.qualifications,
    this.bio,
    this.yearsExperience,
    this.consultationFee,
    this.clinicName,
    this.city,
    this.listingSource = 'registered',
    this.sourceUrl,
    this.designation,
    this.specialtyText,
  });

  factory Doctor.fromJson(Json json) => Doctor(
        id: json['id'].toString(),
        fullName: json['full_name'] as String? ?? 'Doctor',
        verificationStatus: json['verification_status'] as String? ?? 'pending',
        specialties: (json['specialties'] as List? ?? [])
            .map((item) => Specialty.fromJson(item as Json))
            .toList(),
        qualifications: _strings(json['qualifications']),
        bio: json['bio'] as String?,
        yearsExperience: json['years_experience'] as int?,
        consultationFee: _number(json['consultation_fee']),
        clinicName: json['clinic_name'] as String?,
        city: json['city'] as String?,
        listingSource: json['listing_source'] as String? ?? 'registered',
        sourceUrl: json['source_url'] as String?,
        designation: json['designation'] as String?,
        specialtyText: json['specialty_text'] as String?,
      );

  final String id;
  final String fullName;
  final String verificationStatus;
  final List<Specialty> specialties;
  final List<String> qualifications;
  final String? bio;
  final int? yearsExperience;
  final double? consultationFee;
  final String? clinicName;
  final String? city;
  final String listingSource;
  final String? sourceUrl;
  final String? designation;
  final String? specialtyText;

  /// Listed from a public directory: not checked by MediMatch, and booked through the hospital.
  bool get isDirectory => listingSource == 'directory';

  String get specialtyNames => specialties.map((s) => s.name).join(', ');
}

class DoctorPage {
  DoctorPage({required this.items, required this.page, required this.totalPages, required this.total});

  factory DoctorPage.fromJson(Json json) => DoctorPage(
        items: (json['items'] as List).map((item) => Doctor.fromJson(item as Json)).toList(),
        page: json['page'] as int? ?? 1,
        totalPages: json['total_pages'] as int? ?? 1,
        total: json['total'] as int? ?? 0,
      );

  final List<Doctor> items;
  final int page;
  final int totalPages;
  final int total;
}

class Slot {
  Slot({required this.id, required this.start, required this.end, required this.isBooked});

  factory Slot.fromJson(Json json) => Slot(
        id: json['id'].toString(),
        start: _date(json['start_time'])!,
        end: _date(json['end_time'])!,
        isBooked: json['is_booked'] as bool? ?? false,
      );

  final String id;
  final DateTime start;
  final DateTime end;
  final bool isBooked;
}

class Appointment {
  Appointment({
    required this.id,
    required this.status,
    this.start,
    this.end,
    this.doctorName,
    this.doctorPlace,
    this.doctorSpecialties = const [],
    this.patientName,
    this.patientPhone,
    this.depositBdt,
    this.holdExpiresAt,
    this.cancelledBy,
    this.payment,
  });

  factory Appointment.fromJson(Json json) {
    final doctor = json['doctor'] as Json?;
    final patient = json['patient'] as Json?;
    return Appointment(
      id: json['id'].toString(),
      status: json['status'] as String? ?? 'booked',
      start: _date(json['start_time']),
      end: _date(json['end_time']),
      doctorName: doctor?['full_name'] as String?,
      doctorPlace: [doctor?['clinic_name'], doctor?['city']]
          .whereType<String>()
          .where((part) => part.isNotEmpty)
          .join(', '),
      doctorSpecialties: _strings(doctor?['specialties']),
      patientName: patient?['full_name'] as String?,
      patientPhone: patient?['phone'] as String?,
      depositBdt: json['deposit_bdt'] as int?,
      holdExpiresAt: _date(json['hold_expires_at']),
      cancelledBy: json['cancelled_by'] as String?,
      payment: json['payment'] == null ? null : Payment.fromJson(json['payment'] as Json),
    );
  }

  final String id;
  final String status;
  final DateTime? start;
  final DateTime? end;
  final String? doctorName;
  final String? doctorPlace;
  final List<String> doctorSpecialties;
  final String? patientName;
  final String? patientPhone;
  final int? depositBdt;
  final DateTime? holdExpiresAt;
  final String? cancelledBy;
  final Payment? payment;

  bool get isUpcoming =>
      (status == 'booked' || status == 'pending_payment') && (start == null || start!.isAfter(DateTime.now()));

  /// Held, with no transaction ID sent yet
  bool get needsDeposit => status == 'pending_payment' && payment == null;
}

class Payment {
  Payment({
    required this.id,
    required this.amountBdt,
    required this.method,
    required this.transactionId,
    required this.status,
    this.reviewNote,
    this.refundBdt,
    this.refundDueBy,
    this.refundedAt,
    this.refundTransactionId,
  });

  factory Payment.fromJson(Json json) => Payment(
        id: json['id'].toString(),
        amountBdt: json['amount_bdt'] as int? ?? 0,
        method: json['method'] as String? ?? 'bkash',
        transactionId: json['transaction_id'] as String? ?? '',
        status: json['status'] as String? ?? 'pending',
        reviewNote: json['review_note'] as String?,
        refundBdt: json['refund_bdt'] as int?,
        refundDueBy: _date(json['refund_due_by']),
        refundedAt: _date(json['refunded_at']),
        refundTransactionId: json['refund_transaction_id'] as String?,
      );

  final String id;
  final int amountBdt;
  final String method;
  final String transactionId;
  final String status;
  final String? reviewNote;
  final int? refundBdt;
  final DateTime? refundDueBy;
  final DateTime? refundedAt;
  final String? refundTransactionId;

  String get methodName => method == 'nagad' ? 'Nagad' : 'bKash';
}

class PaymentInfo {
  PaymentInfo({
    required this.payToNumber,
    required this.depositPercent,
    required this.patientRefundPercent,
    required this.refundHours,
  });

  factory PaymentInfo.fromJson(Json json) => PaymentInfo(
        payToNumber: json['pay_to_number'] as String? ?? '',
        depositPercent: json['deposit_percent'] as int? ?? 10,
        patientRefundPercent: json['patient_refund_percent'] as int? ?? 50,
        refundHours: json['refund_hours'] as int? ?? 24,
      );

  final String payToNumber;
  final int depositPercent;
  final int patientRefundPercent;
  final int refundHours;
}

class Recommendation {
  Recommendation({
    required this.id,
    required this.fullName,
    required this.specialties,
    required this.matchExplanation,
    this.clinicName,
    this.city,
    this.consultationFee,
    this.soonestSlot,
    this.onlineBooking = true,
  });

  factory Recommendation.fromJson(Json json) => Recommendation(
        id: json['id'].toString(),
        fullName: json['full_name'] as String? ?? 'Doctor',
        specialties: (json['specialties'] as List? ?? [])
            .map((item) => (item as Json)['name'].toString())
            .toList(),
        matchExplanation: json['match_explanation'] as String? ?? '',
        clinicName: json['clinic_name'] as String?,
        city: json['city'] as String?,
        consultationFee: _number(json['consultation_fee']),
        soonestSlot: _date(json['soonest_slot']),
        onlineBooking: json['online_booking'] as bool? ?? true,
      );

  final String id;
  final String fullName;
  final List<String> specialties;
  final String matchExplanation;
  final String? clinicName;
  final String? city;
  final double? consultationFee;
  final DateTime? soonestSlot;
  final bool onlineBooking;
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.fromPatient,
    required this.content,
    this.isEmergency = false,
    this.safetyKind,
    this.recommendations = const [],
  });

  factory ChatMessage.fromJson(Json json) {
    final metadata = json['metadata'] as Json? ?? {};
    return ChatMessage(
      id: json['id'].toString(),
      fromPatient: json['sender'] == 'patient',
      content: json['content'] as String? ?? '',
      isEmergency: metadata['is_emergency'] as bool? ?? false,
      safetyKind: metadata['safety_kind'] as String?,
      recommendations: (metadata['recommendations'] as List? ?? [])
          .map((item) => Recommendation.fromJson(item as Json))
          .toList(),
    );
  }

  final String id;
  final bool fromPatient;
  final String content;
  final bool isEmergency;
  final String? safetyKind;
  final List<Recommendation> recommendations;
}

class ChatReply {
  ChatReply({required this.message, required this.chips});

  factory ChatReply.fromJson(Json json) => ChatReply(
        message: ChatMessage(
          id: DateTime.now().microsecondsSinceEpoch.toString(),
          fromPatient: false,
          content: json['assistant_reply'] as String? ?? '',
          isEmergency: json['is_emergency'] as bool? ?? false,
          safetyKind: json['safety_kind'] as String?,
          recommendations: (json['recommendations'] as List? ?? [])
              .map((item) => Recommendation.fromJson(item as Json))
              .toList(),
        ),
        chips: (json['chips'] as List? ?? [])
            .map((chip) => (chip as Json)['label'].toString())
            .toList(),
      );

  final ChatMessage message;
  final List<String> chips;
}

class Conversation {
  Conversation({required this.id, required this.title, this.createdAt});

  factory Conversation.fromJson(Json json) => Conversation(
        id: json['id'].toString(),
        title: json['title'] as String? ?? 'Chat',
        createdAt: _date(json['created_at']),
      );

  final String id;
  final String title;
  final DateTime? createdAt;
}
