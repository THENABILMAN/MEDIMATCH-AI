/// Shapes returned by the Chikitsync API. Unknown values stay null, never zero.
library;

import 'dart:math' show min;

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

  /// Listed from a public directory: not checked by Chikitsync, and booked through the hospital.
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

/// A coming day patients can take a serial with a doctor.
class SerialDay {
  SerialDay({
    required this.visitDate,
    required this.opens,
    required this.maxSerials,
    required this.serialsLeft,
    required this.minutesPerPatient,
    required this.nextSerial,
  });

  factory SerialDay.fromJson(Json json) => SerialDay(
        visitDate: json['visit_date'] as String,
        opens: _date(json['session_start'])!,
        maxSerials: json['max_serials'] as int? ?? 0,
        serialsLeft: json['serials_left'] as int? ?? 0,
        minutesPerPatient: json['minutes_per_patient'] as int? ?? 10,
        nextSerial: json['next_serial'] as int? ?? 1,
      );

  /// A Dhaka date, YYYY-MM-DD
  final String visitDate;
  final DateTime opens;
  final int maxSerials;
  final int serialsLeft;
  final int minutesPerPatient;
  final int nextSerial;

  bool get isFull => serialsLeft == 0;

  /// The chamber opening plus the patients ahead. An estimate.
  DateTime get turn => opens.add(Duration(minutes: (nextSerial - 1) * minutesPerPatient));
}

/// An hour and minute with no date, such as when a chamber opens.
class ClockTime {
  const ClockTime(this.hour, this.minute);

  factory ClockTime.parse(String text) {
    final parts = text.split(':');
    return ClockTime(int.parse(parts[0]), int.parse(parts[1]));
  }

  final int hour;
  final int minute;

  /// "16:00"
  String get text => '${hour.toString().padLeft(2, '0')}:${minute.toString().padLeft(2, '0')}';

  /// "4:00 PM"
  String get label {
    final twelve = hour % 12 == 0 ? 12 : hour % 12;
    final half = hour < 12 ? 'AM' : 'PM';
    return '$twelve:${minute.toString().padLeft(2, '0')} $half';
  }
}

/// One weekday a doctor sits. Weekday 0 is Sunday and 6 is Saturday; times are Dhaka time.
class ChamberDay {
  ChamberDay({required this.weekday, required this.opens, this.maxSerials = 30, this.minutesPerPatient = 10});

  factory ChamberDay.fromJson(Json json) => ChamberDay(
        weekday: json['weekday'] as int,
        opens: ClockTime.parse(json['start_time'] as String? ?? '16:00'),
        maxSerials: json['max_serials'] as int? ?? 30,
        minutesPerPatient: json['minutes_per_patient'] as int? ?? 10,
      );

  final int weekday;
  final ClockTime opens;
  final int maxSerials;
  final int minutesPerPatient;

  Json toJson() => {
        'weekday': weekday,
        'start_time': opens.text,
        'max_serials': maxSerials,
        'minutes_per_patient': minutesPerPatient,
      };
}

class Closure {
  Closure({required this.closedOn, this.reason});

  factory Closure.fromJson(Json json) =>
      Closure(closedOn: json['closed_on'] as String, reason: json['reason'] as String?);

  /// A Dhaka date, YYYY-MM-DD
  final String closedOn;
  final String? reason;
}

class Appointment {
  Appointment({
    required this.id,
    required this.status,
    this.patientId,
    this.visitDate,
    this.serialNo,
    this.opens,
    this.nowServing,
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
    this.doctorId,
    this.aheadInQueue,
    this.chamberStatus,
    this.backAt,
    this.delayMinutes = 0,
    this.chamberNote,
    this.hasDesk = false,
  });

  factory Appointment.fromJson(Json json) {
    final doctor = json['doctor'] as Json?;
    final patient = json['patient'] as Json?;
    return Appointment(
      id: json['id'].toString(),
      status: json['status'] as String? ?? 'booked',
      patientId: json['patient_id']?.toString(),
      visitDate: json['visit_date'] as String?,
      serialNo: json['serial_no'] as int?,
      opens: _date(json['session_start']),
      nowServing: json['now_serving'] as int?,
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
      doctorId: json['doctor_id']?.toString(),
      aheadInQueue: json['patients_ahead'] as int?,
      chamberStatus: json['chamber_status'] as String?,
      backAt: _date(json['back_at']),
      delayMinutes: json['delay_minutes'] as int? ?? 0,
      chamberNote: json['chamber_note'] as String?,
      hasDesk: doctor?['has_desk'] as bool? ?? false,
    );
  }

  final String id;
  final String status;
  final String? doctorId;

  /// Waiting patients ahead in the call order, which the chamber can change
  final int? aheadInQueue;

  /// not_started, in_chamber, on_break, away or done
  final String? chamberStatus;

  /// When a doctor on a break or away is expected back
  final DateTime? backAt;
  final int delayMinutes;
  final String? chamberNote;

  /// Only a doctor with an account has a chamber desk to message
  final bool hasDesk;
  final String? patientId;
  final String? visitDate;
  final int? serialNo;

  /// When the chamber opens that day
  final DateTime? opens;

  /// On the day, the serial the doctor is seeing now
  final int? nowServing;

  /// The estimated turn, worked out from the serial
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

  /// A serial stays upcoming for its whole chamber day, however early the doctor reaches it.
  bool get isUpcoming {
    if (status != 'booked' && status != 'pending_payment') return false;
    final dayEnd = visitDate == null ? null : DateTime.tryParse('${visitDate}T23:59:59+06:00');
    final end = dayEnd ?? start;
    return end == null || end.isAfter(DateTime.now());
  }

  /// The chamber has opened for this visit, so it can be marked seen or not coming.
  bool get chamberOpened {
    final at = opens ?? start;
    return at != null && !at.isAfter(DateTime.now());
  }

  /// How many patients are still ahead, once the doctor has started the day.
  int? get patientsAhead {
    if (serialNo == null || nowServing == null) return null;
    if (aheadInQueue != null) return aheadInQueue;
    final ahead = serialNo! - nowServing!;
    return ahead < 0 ? 0 : ahead;
  }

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

/// What Medi has understood so far, for the patient to check.
class ChatNotes {
  ChatNotes({this.findings = const [], this.city, this.likely});

  factory ChatNotes.fromJson(Json json) => ChatNotes(
        findings: _strings(json['findings']),
        city: json['city'] as String?,
        likely: json['likely'] as String?,
      );

  final List<String> findings;
  final String? city;
  final String? likely;

  bool get isEmpty => findings.isEmpty && city == null && likely == null;

  List<String> get lines => [
        for (final finding in findings)
          if (finding.isNotEmpty) finding[0].toUpperCase() + finding.substring(1),
        // The API's word for any city
        if (city != null) city == 'Bangladesh' ? 'Anywhere in Bangladesh' : 'Looking in $city',
      ];
}

ChatNotes? _notes(Object? json) => json == null ? null : ChatNotes.fromJson(json as Json);

/// A conversation as it is opened again.
class ChatHistory {
  ChatHistory({required this.messages, this.notes});

  factory ChatHistory.fromJson(Json json) => ChatHistory(
        messages: (json['messages'] as List).map((item) => ChatMessage.fromJson(item as Json)).toList(),
        notes: _notes(json['notes']),
      );

  final List<ChatMessage> messages;
  final ChatNotes? notes;
}

class ChatReply {
  ChatReply({required this.message, required this.chips, this.notes});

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
        notes: _notes(json['notes']),
      );

  final ChatMessage message;
  final List<String> chips;
  final ChatNotes? notes;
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

class Medicine {
  Medicine({required this.name, this.dose = '', this.frequency = '', this.duration = '', this.instructions = ''});

  factory Medicine.fromJson(Json json) => Medicine(
        name: json['name'] as String? ?? '',
        dose: json['dose'] as String? ?? '',
        frequency: json['frequency'] as String? ?? '',
        duration: json['duration'] as String? ?? '',
        instructions: json['instructions'] as String? ?? '',
      );

  final String name;
  final String dose;
  final String frequency;
  final String duration;
  final String instructions;

  /// "1 tablet · 1+0+1 · 7 days"
  String get line => [dose, frequency, duration].where((part) => part.trim().isNotEmpty).join(' · ');

  Json toJson() => {'name': name, 'dose': dose, 'frequency': frequency, 'duration': duration, 'instructions': instructions};
}

class LabTest {
  LabTest({required this.name, this.note = ''});

  factory LabTest.fromJson(Json json) =>
      LabTest(name: json['name'] as String? ?? '', note: json['note'] as String? ?? '');

  final String name;
  final String note;

  Json toJson() => {'name': name, 'note': note};
}

class LabReport {
  LabReport({required this.id, required this.fileName, required this.createdAt, this.note, this.seenAt});

  factory LabReport.fromJson(Json json) => LabReport(
        id: json['id'].toString(),
        fileName: json['file_name'] as String? ?? 'Report',
        note: json['note'] as String?,
        seenAt: _date(json['seen_at']),
        createdAt: _date(json['created_at']) ?? DateTime.now(),
      );

  final String id;
  final String fileName;
  final String? note;
  final DateTime? seenAt;
  final DateTime createdAt;
}

/// A prescription, tests and advice a doctor wrote for a patient.
class MedicalRecord {
  MedicalRecord({
    required this.id,
    required this.status,
    required this.doctorName,
    required this.patientId,
    required this.patientName,
    required this.createdAt,
    this.doctorDetails = const [],
    this.appointmentId,
    this.visitTime,
    this.diagnosis,
    this.medicines = const [],
    this.tests = const [],
    this.advice,
    this.followUpDate,
    this.sentAt,
    this.readAt,
    this.replacesId,
    this.replacedById,
    this.reports = const [],
    this.privateNote,
  });

  factory MedicalRecord.fromJson(Json json) {
    final doctor = json['doctor'] as Json? ?? {};
    final patient = json['patient'] as Json? ?? {};
    final bmdc = doctor['bmdc_number'] as String?;
    return MedicalRecord(
      id: json['id'].toString(),
      status: json['status'] as String? ?? 'sent',
      doctorName: doctor['full_name'] as String? ?? 'Doctor',
      doctorDetails: [
        _strings(doctor['qualifications']).join(', '),
        _strings(doctor['specialties']).join(', '),
        [doctor['clinic_name'], doctor['city']].whereType<String>().where((p) => p.isNotEmpty).join(', '),
        if (bmdc != null && bmdc.isNotEmpty) 'BMDC $bmdc',
      ].where((line) => line.isNotEmpty).toList(),
      patientId: patient['id']?.toString() ?? '',
      patientName: patient['full_name'] as String? ?? 'Patient',
      appointmentId: json['appointment_id'] as String?,
      visitTime: _date(json['visit_time']),
      diagnosis: json['diagnosis'] as String?,
      medicines: (json['medicines'] as List? ?? []).map((item) => Medicine.fromJson(item as Json)).toList(),
      tests: (json['tests'] as List? ?? []).map((item) => LabTest.fromJson(item as Json)).toList(),
      advice: json['advice'] as String?,
      followUpDate: json['follow_up_date'] is String ? DateTime.tryParse(json['follow_up_date'] as String) : null,
      sentAt: _date(json['sent_at']),
      readAt: _date(json['read_at']),
      replacesId: json['replaces_id'] as String?,
      replacedById: json['replaced_by_id'] as String?,
      reports: (json['reports'] as List? ?? []).map((item) => LabReport.fromJson(item as Json)).toList(),
      privateNote: json['private_note'] as String?,
      createdAt: _date(json['created_at']) ?? DateTime.now(),
    );
  }

  final String id;
  final String status;
  final String doctorName;
  final List<String> doctorDetails;
  final String patientId;
  final String patientName;
  final String? appointmentId;
  final DateTime? visitTime;
  final String? diagnosis;
  final List<Medicine> medicines;
  final List<LabTest> tests;
  final String? advice;
  final DateTime? followUpDate;
  final DateTime? sentAt;
  final DateTime? readAt;
  final String? replacesId;
  final String? replacedById;
  final List<LabReport> reports;
  final String? privateNote;
  final DateTime createdAt;

  bool get isDraft => status == 'draft';

  /// "2 medicines · 1 test · Advice"
  String get summary => [
        if (medicines.isNotEmpty) '${medicines.length} ${medicines.length == 1 ? 'medicine' : 'medicines'}',
        if (tests.isNotEmpty) '${tests.length} ${tests.length == 1 ? 'test' : 'tests'}',
        if ((advice ?? '').isNotEmpty || (diagnosis ?? '').isNotEmpty) 'Advice',
      ].join(' · ');
}

class PatientSummary {
  PatientSummary({
    required this.id,
    required this.fullName,
    required this.visits,
    required this.records,
    required this.newReports,
    this.phone,
    this.lastVisit,
    this.nextVisit,
  });

  factory PatientSummary.fromJson(Json json) => PatientSummary(
        id: json['id'].toString(),
        fullName: json['full_name'] as String? ?? 'Patient',
        phone: json['phone'] as String?,
        visits: json['visits'] as int? ?? 0,
        lastVisit: _date(json['last_visit']),
        nextVisit: _date(json['next_visit']),
        records: json['records'] as int? ?? 0,
        newReports: json['new_reports'] as int? ?? 0,
      );

  final String id;
  final String fullName;
  final String? phone;
  final int visits;
  final DateTime? lastVisit;
  final DateTime? nextVisit;
  final int records;
  final int newReports;
}

class PatientVisit {
  PatientVisit({required this.appointmentId, required this.status, this.start});

  factory PatientVisit.fromJson(Json json) => PatientVisit(
        appointmentId: json['appointment_id'].toString(),
        status: json['status'] as String? ?? 'booked',
        start: _date(json['start_time']),
      );

  final String appointmentId;
  final String status;
  final DateTime? start;
}

class PatientDetail {
  PatientDetail({required this.patient, required this.visits, required this.records});

  factory PatientDetail.fromJson(Json json) => PatientDetail(
        patient: PatientSummary.fromJson(json['patient'] as Json),
        visits: (json['visits'] as List? ?? []).map((item) => PatientVisit.fromJson(item as Json)).toList(),
        records: (json['records'] as List? ?? []).map((item) => MedicalRecord.fromJson(item as Json)).toList(),
      );

  final PatientSummary patient;
  final List<PatientVisit> visits;
  final List<MedicalRecord> records;
}

const chamberStatusNames = {
  'not_started': 'Not started',
  'in_chamber': 'In the chamber',
  'on_break': 'On a break',
  'away': 'Away',
  'done': 'Finished for today',
};

/// A doctor an assistant works for.
class AssistedDoctor {
  AssistedDoctor({required this.doctorId, required this.fullName, this.clinicName});

  factory AssistedDoctor.fromJson(Json json) => AssistedDoctor(
        doctorId: json['doctor_id'].toString(),
        fullName: json['full_name'] as String? ?? 'Doctor',
        clinicName: json['clinic_name'] as String?,
      );

  final String doctorId;
  final String fullName;
  final String? clinicName;
}

/// One serial on the day board, in call order.
class QueueEntry {
  QueueEntry({
    required this.appointmentId,
    required this.status,
    required this.patientName,
    this.serialNo,
    this.patientPhone,
    this.turn,
    this.ahead,
    this.depositChecked = false,
  });

  factory QueueEntry.fromJson(Json json) => QueueEntry(
        appointmentId: json['appointment_id'].toString(),
        status: json['status'] as String? ?? 'booked',
        patientName: json['patient_name'] as String? ?? 'Patient',
        serialNo: json['serial_no'] as int?,
        patientPhone: json['patient_phone'] as String?,
        turn: _date(json['turn']),
        ahead: json['ahead'] as int?,
        depositChecked: json['deposit_checked'] as bool? ?? false,
      );

  final String appointmentId;
  final String status;
  final String patientName;
  final int? serialNo;
  final String? patientPhone;
  final DateTime? turn;
  final int? ahead;
  final bool depositChecked;

  bool get waiting => status == 'booked' || status == 'pending_payment';
}

/// One chamber day as the doctor and their assistants run it.
class DayBoard {
  DayBoard({
    required this.day,
    required this.sits,
    required this.closed,
    required this.status,
    this.backAt,
    this.delayMinutes = 0,
    this.note,
    this.opens,
    this.nowServing,
    this.entries = const [],
  });

  factory DayBoard.fromJson(Json json) => DayBoard(
        day: json['day'] as String? ?? '',
        sits: json['sits'] as bool? ?? false,
        closed: json['closed'] as bool? ?? false,
        status: json['status'] as String? ?? 'not_started',
        backAt: _date(json['back_at']),
        delayMinutes: json['delay_minutes'] as int? ?? 0,
        note: json['note'] as String?,
        opens: _date(json['session_start']),
        nowServing: json['now_serving'] as int?,
        entries: (json['entries'] as List? ?? []).map((item) => QueueEntry.fromJson(item as Json)).toList(),
      );

  final String day;
  final bool sits;
  final bool closed;
  final String status;
  final DateTime? backAt;
  final int delayMinutes;
  final String? note;
  final DateTime? opens;
  final int? nowServing;
  final List<QueueEntry> entries;
}

/// A chat between a patient and a doctor's chamber.
class DeskThread {
  DeskThread({
    required this.id,
    required this.doctorName,
    required this.patientName,
    required this.lastMessageAt,
    this.lastMessage,
    this.unread = false,
  });

  factory DeskThread.fromJson(Json json) => DeskThread(
        id: json['id'].toString(),
        doctorName: json['doctor_name'] as String? ?? 'Doctor',
        patientName: json['patient_name'] as String? ?? 'Patient',
        lastMessageAt: _date(json['last_message_at']) ?? DateTime.now(),
        lastMessage: json['last_message'] as String?,
        unread: json['unread'] as bool? ?? false,
      );

  final String id;
  final String doctorName;
  final String patientName;
  final DateTime lastMessageAt;
  final String? lastMessage;
  final bool unread;
}

class DeskMessage {
  DeskMessage({required this.id, required this.senderRole, required this.body, required this.createdAt, this.senderName});

  factory DeskMessage.fromJson(Json json) => DeskMessage(
        id: json['id'].toString(),
        senderRole: json['sender_role'] as String? ?? 'notice',
        senderName: json['sender_name'] as String?,
        body: json['body'] as String? ?? '',
        createdAt: _date(json['created_at']) ?? DateTime.now(),
      );

  final String id;

  /// patient, assistant, doctor, or notice for a message the chamber posts by itself
  final String senderRole;
  final String? senderName;
  final String body;
  final DateTime createdAt;
}

String _joined(List<String?> parts, String separator) =>
    parts.whereType<String>().where((part) => part.trim().isNotEmpty).join(separator);

/// A shop that delivers medicines. No payment number means cash on delivery only.
class Pharmacy {
  Pharmacy({
    required this.id,
    required this.name,
    required this.isOpen,
    required this.deliveryFee,
    required this.deliveryFeeOutside,
    this.address,
    this.phone,
    this.paymentNumber,
  });

  factory Pharmacy.fromJson(Json json) => Pharmacy(
        id: json['id'].toString(),
        name: json['name'] as String? ?? 'Pharmacy',
        isOpen: json['is_open'] as bool? ?? false,
        deliveryFee: json['delivery_fee_bdt'] as int? ?? 0,
        deliveryFeeOutside: json['delivery_fee_outside_bdt'] as int? ?? 0,
        address: json['address'] as String?,
        phone: json['phone'] as String?,
        paymentNumber: json['payment_number'] as String?,
      );

  final String id;
  final String name;
  final bool isOpen;

  /// Inside Dhaka City
  final int deliveryFee;
  final int deliveryFeeOutside;
  final String? address;
  final String? phone;
  final String? paymentNumber;

  /// Null until the patient has said where the order goes.
  int? feeTo(String region) => switch (region) {
        '' => null,
        'Dhaka City' => deliveryFee,
        _ => deliveryFeeOutside,
      };
}

/// A coupon the pharmacy gave out, once the server has accepted it.
class CouponOffer {
  CouponOffer({required this.code, required this.percentOff, required this.minSubtotal});

  factory CouponOffer.fromJson(Json json) => CouponOffer(
        code: json['code'] as String? ?? '',
        percentOff: json['percent_off'] as int? ?? 0,
        minSubtotal: json['min_subtotal_bdt'] as int? ?? 0,
      );

  final String code;
  final int percentOff;
  final int minSubtotal;

  /// Off the medicines only. The database rounds the same way and refuses an order that differs.
  int off(int subtotal) =>
      subtotal < minSubtotal ? 0 : min((subtotal * percentOff + 50) ~/ 100, subtotal - 1);
}

class DeliveryRegion {
  DeliveryRegion({required this.name, required this.districts});

  factory DeliveryRegion.fromJson(Json json) => DeliveryRegion(
        name: json['name'] as String? ?? '',
        districts: {
          for (final district in (json['districts'] as List? ?? []).cast<Json>())
            district['name'] as String: _strings(district['areas']),
        },
      );

  final String name;

  /// Each with its areas. With none listed, the patient types one
  final Map<String, List<String>> districts;
}

/// A product the pharmacy sells. `Medicine` is what a doctor wrote, this is what can be bought.
class PharmacyMedicine {
  PharmacyMedicine({
    required this.id,
    required this.name,
    required this.price,
    required this.inStock,
    this.genericName,
    this.strength,
    this.form,
    this.manufacturer,
  });

  factory PharmacyMedicine.fromJson(Json json) => PharmacyMedicine(
        id: json['id'].toString(),
        name: json['name'] as String? ?? '',
        price: _number(json['price_bdt']) ?? 0,
        inStock: json['in_stock'] as bool? ?? false,
        genericName: json['generic_name'] as String?,
        strength: json['strength'] as String?,
        form: json['form'] as String?,
        manufacturer: json['manufacturer'] as String?,
      );

  final String id;
  final String name;
  final double price;
  final bool inStock;
  final String? genericName;
  final String? strength;
  final String? form;
  final String? manufacturer;

  String get title => _joined([name, strength], ' ');
  String get detail => _joined([form, genericName, manufacturer], ' · ');
}

/// One line read from a prescription, with the products that could be it.
class ReadLine {
  ReadLine({required this.title, required this.directions, required this.match, required this.options, this.suggestion, this.quantity});

  factory ReadLine.fromJson(Json json) => ReadLine(
        title: _joined([json['form'] as String?, json['name'] as String?, json['strength'] as String?], ' '),
        directions: _joined([json['dose'] as String?, json['duration'] as String?], ' · '),
        match: json['match'] as String? ?? 'none',
        options: (json['options'] as List? ?? []).map((item) => PharmacyMedicine.fromJson(item as Json)).toList(),
        suggestion: json['suggestion'] as String?,
        quantity: json['quantity'] as int?,
      );

  final String title;
  final String directions;

  /// sure is an exact product, check must be chosen by the patient, none has no options
  final String match;
  final List<PharmacyMedicine> options;

  /// Why the first option is recommended: exact, same or closest. Null when none is clearly right
  final String? suggestion;

  /// For the whole course, or null when the dose was not clear
  final int? quantity;
}

class PrescriptionRead {
  PrescriptionRead({required this.id, required this.lines});

  factory PrescriptionRead.fromJson(Json json) => PrescriptionRead(
        id: json['id'].toString(),
        lines: (json['lines'] as List? ?? []).map((item) => ReadLine.fromJson(item as Json)).toList(),
      );

  final String id;
  final List<ReadLine> lines;
}

class CartItem {
  CartItem({required this.medicine, required this.quantity, required this.lineTotal});

  factory CartItem.fromJson(Json json) => CartItem(
        medicine: PharmacyMedicine.fromJson(json['medicine'] as Json),
        quantity: json['quantity'] as int? ?? 1,
        lineTotal: _number(json['line_total_bdt']) ?? 0,
      );

  final PharmacyMedicine medicine;
  final int quantity;
  final double lineTotal;
}

class Cart {
  Cart({
    required this.items,
    required this.subtotal,
    required this.hasPrescription,
    this.pharmacy,
  });

  factory Cart.fromJson(Json json) => Cart(
        pharmacy: json['pharmacy'] == null ? null : Pharmacy.fromJson(json['pharmacy'] as Json),
        items: (json['items'] as List? ?? []).map((item) => CartItem.fromJson(item as Json)).toList(),
        subtotal: json['subtotal_bdt'] as int? ?? 0,
        hasPrescription: json['has_prescription'] as bool? ?? false,
      );

  final Pharmacy? pharmacy;
  final List<CartItem> items;

  /// The medicines alone. Delivery is added once the patient says where
  final int subtotal;
  final bool hasPrescription;
}

/// A medicine as it was when ordered. A later price change does not alter it.
class OrderItem {
  OrderItem({
    required this.name,
    required this.unitPrice,
    required this.quantity,
    required this.prescribed,
    this.genericName,
    this.strength,
    this.form,
  });

  factory OrderItem.fromJson(Json json) => OrderItem(
        name: json['name'] as String? ?? '',
        unitPrice: _number(json['unit_price_bdt']) ?? 0,
        quantity: json['quantity'] as int? ?? 1,
        prescribed: json['prescription_id'] != null || json['record_id'] != null,
        genericName: json['generic_name'] as String?,
        strength: json['strength'] as String?,
        form: json['form'] as String?,
      );

  final String name;
  final double unitPrice;
  final int quantity;

  /// False when the patient added it without a prescription
  final bool prescribed;
  final String? genericName;
  final String? strength;
  final String? form;

  String get title => _joined([name, strength], ' ');
  String get detail => _joined([form, genericName], ' · ');
}

/// What was prescribed, for the pharmacist to compare with the order.
class PrescriptionSource {
  PrescriptionSource({required this.isPhoto, required this.id, required this.lines, this.doctorName});

  factory PrescriptionSource.fromJson(Json json) => PrescriptionSource(
        isPhoto: json['kind'] == 'photo',
        id: json['id'].toString(),
        lines: _strings(json['lines']),
        doctorName: json['doctor_name'] as String?,
      );

  final bool isPhoto;
  final String id;
  final List<String> lines;
  final String? doctorName;
}

class MedicineOrder {
  MedicineOrder({
    required this.id,
    required this.number,
    required this.status,
    required this.pharmacy,
    required this.recipientName,
    required this.phone,
    required this.address,
    required this.items,
    required this.subtotal,
    required this.deliveryFee,
    required this.total,
    required this.discount,
    required this.monthly,
    required this.repeatDue,
    required this.paymentMethod,
    required this.paymentStatus,
    required this.placedAt,
    this.note,
    this.senderNumber,
    this.transactionId,
    this.refundTransactionId,
    this.closedReason,
    this.acceptedAt,
    this.packedAt,
    this.sentAt,
    this.closedAt,
    this.sources = const [],
  });

  factory MedicineOrder.fromJson(Json json) => MedicineOrder(
        id: json['id'].toString(),
        number: json['order_no'] as int? ?? 0,
        status: json['status'] as String? ?? 'placed',
        pharmacy: Pharmacy.fromJson(json['pharmacy'] as Json),
        recipientName: json['recipient_name'] as String? ?? '',
        phone: json['phone'] as String? ?? '',
        address: json['full_address'] as String? ?? '',
        note: json['note'] as String?,
        items: (json['items'] as List? ?? []).map((item) => OrderItem.fromJson(item as Json)).toList(),
        subtotal: json['subtotal_bdt'] as int? ?? 0,
        deliveryFee: json['delivery_fee_bdt'] as int? ?? 0,
        total: json['total_bdt'] as int? ?? 0,
        discount: json['discount_bdt'] as int? ?? 0,
        monthly: json['monthly'] as bool? ?? false,
        repeatDue: json['repeat_due'] as bool? ?? false,
        paymentMethod: json['payment_method'] as String? ?? 'cash',
        paymentStatus: json['payment_status'] as String? ?? 'on_delivery',
        senderNumber: json['sender_number'] as String?,
        transactionId: json['transaction_id'] as String?,
        refundTransactionId: json['refund_transaction_id'] as String?,
        closedReason: json['closed_reason'] as String?,
        placedAt: _date(json['placed_at']) ?? DateTime.now(),
        acceptedAt: _date(json['accepted_at']),
        packedAt: _date(json['packed_at']),
        sentAt: _date(json['sent_at']),
        closedAt: _date(json['closed_at']),
        sources: (json['sources'] as List? ?? []).map((item) => PrescriptionSource.fromJson(item as Json)).toList(),
      );

  final String id;
  final int number;

  /// placed, accepted, packed, on_the_way, delivered, rejected or cancelled
  final String status;
  final Pharmacy pharmacy;
  final String recipientName;
  final String phone;

  /// With its area, district and region
  final String address;
  final String? note;
  final List<OrderItem> items;
  final int subtotal;
  final int deliveryFee;
  final int total;
  final int discount;
  final bool monthly;

  /// A month has passed since a monthly order
  final bool repeatDue;

  /// cash, bkash or nagad
  final String paymentMethod;

  /// on_delivery, checking, paid, not_paid, refund_due or refunded
  final String paymentStatus;
  final String? senderNumber;
  final String? transactionId;
  final String? refundTransactionId;
  final String? closedReason;
  final DateTime placedAt;
  final DateTime? acceptedAt;
  final DateTime? packedAt;
  final DateTime? sentAt;
  final DateTime? closedAt;

  /// Only the pharmacy is sent these
  final List<PrescriptionSource> sources;

  bool get isStopped => status == 'rejected' || status == 'cancelled';
  bool get canCancel => status == 'placed' || status == 'accepted';
  bool get isCash => paymentMethod == 'cash';
}

class MedicinePage {
  MedicinePage({required this.items, required this.total});

  factory MedicinePage.fromJson(Json json) => MedicinePage(
        items: (json['items'] as List? ?? []).map((item) => PharmacyMedicine.fromJson(item as Json)).toList(),
        total: json['total'] as int? ?? 0,
      );

  final List<PharmacyMedicine> items;
  final int total;
}
