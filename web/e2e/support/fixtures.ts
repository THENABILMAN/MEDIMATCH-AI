import type { Appointment, DoctorProfile, SerialDay, Specialty, UserProfile, UserRole } from '../../src/types'

// Shaped from backend/scripts/seed.py. Used only by tests and never shipped.
export const SPECIALTIES: Specialty[] = [
  { id: 's1', name: 'Neurology', description: 'Headaches, migraines, seizures and nerve conditions.' },
  { id: 's2', name: 'Cardiology', description: 'Heart and blood vessel conditions.' },
  { id: 's3', name: 'General Medicine', description: 'First assessment for most adult health concerns.' },
]

function doctor(id: string, full_name: string, specialty: Specialty, fee: number, years: number, city: string, clinic: string): DoctorProfile {
  return {
    id,
    user_id: `u-${id}`,
    full_name,
    bio: `Consultant in ${specialty.name.toLowerCase()} with ${years} years of hospital practice, focused on careful assessment and clear follow-up plans for adults.`,
    qualifications: ['MBBS (DMC)', 'FCPS (Medicine)'],
    years_experience: years,
    consultation_fee: fee,
    clinic_name: clinic,
    city,
    verification_status: 'approved',
    specialties: [specialty],
    created_at: '2026-09-01T04:00:00Z',
  }
}

export const DOCTORS: DoctorProfile[] = [
  doctor('d1', 'Dr. Kazi Ahmed', SPECIALTIES[0], 1500, 16, 'Dhaka', 'Square Hospital'),
  doctor('d2', 'Dr. Rubina Akhter', SPECIALTIES[0], 1200, 11, 'Dhaka', 'Labaid Specialized Hospital'),
  doctor('d3', 'Dr. Mahmudul Hasan', SPECIALTIES[2], 800, 9, 'Dhaka', 'Popular Diagnostic Centre'),
  doctor('d4', 'Dr. Samira Rahman', SPECIALTIES[1], 1800, 19, 'Chattogram', 'Chevron Clinical Laboratory'),
  // Listed from a public directory: not verified, no online booking, and some facts unknown
  {
    ...doctor('d5', 'Dr. Nusrat Jahan', SPECIALTIES[0], 0, 0, 'Dhaka', 'Dhaka Medical College & Hospital'),
    user_id: undefined,
    consultation_fee: null,
    years_experience: null,
    listing_source: 'directory',
    source_url: 'https://directory.test/dr-nusrat-jahan/',
    designation: 'Associate Professor, Neurology',
    specialty_text: 'Neurology (Brain, Nerve, Stroke & Headache) Specialist',
    bio: 'Brain, nerve, stroke and headache diseases.',
  },
]

/** A Dhaka date some days from now, as YYYY-MM-DD. */
export function dhakaDate(daysAhead: number): string {
  return new Date(Date.now() + 6 * 3600000 + daysAhead * 86400000).toISOString().slice(0, 10)
}

/** The doctor sits the next six days from 4:00 PM Dhaka time, 10:00 in UTC, with 30 serials each. */
export function buildDays(): SerialDay[] {
  return [1, 2, 3, 4, 5, 6].map((ahead) => {
    const visit_date = dhakaDate(ahead)
    return {
      visit_date,
      session_start: `${visit_date}T10:00:00Z`,
      max_serials: 30,
      serials_left: 30,
      minutes_per_patient: 10,
      next_serial: 1,
    }
  })
}
export const USERS: Record<UserRole, UserProfile> = {
  patient: {
    id: 'a0000000-0000-0000-0000-000000000002',
    email: 'patient@medimatch.test',
    role: 'patient',
    full_name: 'Demo Patient Karim',
    phone: '+8801710000002',
    ai_consent_at: '2026-10-01T04:00:00Z',
  },
  doctor: {
    id: 'a0000000-0000-0000-0000-000000000003',
    email: 'doctor@medimatch.test',
    role: 'doctor',
    full_name: 'Dr. Tanvir Hasan',
    phone: '+8801710000003',
  },
  assistant: {
    id: 'a0000000-0000-0000-0000-000000000004',
    email: 'assistant@gmail.com',
    role: 'assistant',
    full_name: 'Rina Akter',
  },
  pharmacy: {
    id: 'a0000000-0000-0000-0000-000000000005',
    email: 'pharmacy@gmail.com',
    role: 'pharmacy',
    full_name: 'Sadia Rahman',
  },
  admin: {
    id: 'a0000000-0000-0000-0000-000000000001',
    email: 'admin@medimatch.test',
    role: 'admin',
    full_name: 'Chikitsync Platform Admin',
  },
}

export const EMERGENCY_REPLY =
  'EMERGENCY ALERT: Based on your symptoms, this may require immediate emergency medical care.\n\n' +
  'Please call 999 immediately or proceed directly to the nearest hospital emergency room.\n' +
  'Do not wait for an online doctor appointment. Emergency medical personnel should evaluate you without delay.'

export const DISCLAIMER =
  'Hello! I am your Chikitsync Assistant.\n\nMedical Disclaimer: I am an AI assistant designed solely to help you find qualified medical specialists. I do not provide medical diagnosis, clinical treatment plans, or drug prescriptions. If you are experiencing a life-threatening medical emergency, please call 999 immediately.\n\nPlease describe your symptoms, how long you\'ve had them, and your preferred city or location.'

export function appointmentFor(doctorProfile: DoctorProfile, day: SerialDay, patient: UserProfile, serial = day.next_serial): Appointment {
  const turn = new Date(new Date(day.session_start).getTime() + (serial - 1) * day.minutes_per_patient * 60000)
  return {
    id: `appt-${doctorProfile.id}-${day.visit_date}-${serial}`,
    patient_id: patient.id,
    doctor_id: doctorProfile.id,
    status: 'booked',
    visit_date: day.visit_date,
    serial_no: serial,
    session_start: day.session_start,
    now_serving: null,
    created_at: new Date().toISOString(),
    start_time: turn.toISOString(),
    end_time: new Date(turn.getTime() + day.minutes_per_patient * 60000).toISOString(),
    doctor: {
      id: doctorProfile.id,
      full_name: doctorProfile.full_name ?? '',
      clinic_name: doctorProfile.clinic_name,
      city: doctorProfile.city ?? '',
      consultation_fee: doctorProfile.consultation_fee ?? 0,
      specialties: doctorProfile.specialties.map((item) => item.name),
    },
    patient: { id: patient.id, full_name: patient.full_name, phone: patient.phone },
  }
}

export const CRISIS_REPLY = 'Thank you for telling me.\n\nPlease call 999 now, or reach out to someone you trust.'
