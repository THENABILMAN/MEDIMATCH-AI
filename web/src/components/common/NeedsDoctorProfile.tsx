import type { ReactNode } from 'react'
import { Navigate, useLocation } from 'react-router-dom'
import { ApiError } from '../../api/client'
import { useMyDoctorProfile } from '../../api/hooks'

const SETUP = '/doctor/onboarding'

/** A doctor who signed up but has no profile yet starts at setup, rather than at pages that need one. */
export function NeedsDoctorProfile({ children }: { children: ReactNode }) {
  const { pathname } = useLocation()
  const profile = useMyDoctorProfile(pathname !== SETUP)
  if (pathname !== SETUP && profile.error instanceof ApiError && profile.error.status === 404) {
    return <Navigate to={SETUP} replace />
  }
  return <>{children}</>
}
