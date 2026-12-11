import { useTranslation } from 'react-i18next'
import { useAssistedDoctors, useMyDoctorProfile } from '../../api/hooks'
import { useAuth } from '../../contexts/AuthContext'
import { useUrlState } from '../../lib/url-state'
import type { AssistedDoctor } from '../../types'
import { Select } from '../ui/select'

interface ChamberChoice {
  doctorId: string | undefined
  doctors: AssistedDoctor[]
  isPending: boolean
  error: unknown
  refetch: () => void
}

/**
 * The chamber these pages work on. An assistant may serve several doctors and picks one, kept in the URL.
 * A doctor always works on their own.
 */
export function useChamberDoctor(): ChamberChoice {
  const { role } = useAuth()
  const { params } = useUrlState()
  const assisted = useAssistedDoctors(role === 'assistant')
  const own = useMyDoctorProfile(role === 'doctor')
  if (role === 'doctor') {
    return {
      doctorId: own.data?.id,
      doctors: [],
      isPending: own.isPending,
      error: own.error,
      refetch: () => void own.refetch(),
    }
  }
  const doctors = assisted.data ?? []
  const wanted = params.get('doctor')
  const chosen = doctors.find((doctor) => doctor.doctor_id === wanted) ?? doctors[0]
  return {
    doctorId: chosen?.doctor_id,
    doctors,
    isPending: assisted.isPending,
    error: assisted.error,
    refetch: () => void assisted.refetch(),
  }
}

/** Shown only to an assistant who serves more than one doctor. */
export function DoctorPicker({ choice }: { choice: ChamberChoice }) {
  const { t } = useTranslation()
  const { set } = useUrlState()
  if (choice.doctors.length < 2 || !choice.doctorId) return null
  return (
    <Select
      aria-label={t('desk.chooseDoctor')}
      value={choice.doctorId}
      onValueChange={(doctor) => set({ doctor })}
      className="w-full md:w-72"
      options={choice.doctors.map((doctor) => ({
        value: doctor.doctor_id,
        label: [doctor.full_name, doctor.clinic_name].filter(Boolean).join(' · '),
      }))}
    />
  )
}
