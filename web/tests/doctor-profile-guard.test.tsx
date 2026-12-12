import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { api, ApiError } from '../src/api/client'
import { NeedsDoctorProfile } from '../src/components/common/NeedsDoctorProfile'

function at(path: string) {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  render(
    <QueryClientProvider client={client}>
      <MemoryRouter initialEntries={[path]}>
        <Routes>
          <Route path="/doctor/onboarding" element={<NeedsDoctorProfile><div>Setup page</div></NeedsDoctorProfile>} />
          <Route path="/doctor/verification" element={<NeedsDoctorProfile><div>Verification page</div></NeedsDoctorProfile>} />
        </Routes>
      </MemoryRouter>
    </QueryClientProvider>,
  )
}

describe('NeedsDoctorProfile', () => {
  afterEach(() => vi.restoreAllMocks())

  it('sends a doctor with no profile yet to setup', async () => {
    vi.spyOn(api.doctors, 'getMyProfile').mockRejectedValue(new ApiError(404, 'Doctor profile not found for this user'))
    at('/doctor/verification')
    expect(await screen.findByText('Setup page')).toBeInTheDocument()
  })

  it('leaves a doctor with a profile where they are', async () => {
    vi.spyOn(api.doctors, 'getMyProfile').mockResolvedValue({ id: 'd1' } as never)
    at('/doctor/verification')
    expect(await screen.findByText('Verification page')).toBeInTheDocument()
  })

  it('does not look for a profile on the setup page itself', () => {
    const lookup = vi.spyOn(api.doctors, 'getMyProfile')
    at('/doctor/onboarding')
    expect(screen.getByText('Setup page')).toBeInTheDocument()
    expect(lookup).not.toHaveBeenCalled()
  })
})
