import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { api, ApiError } from '../src/api/client'
import { ToastProvider } from '../src/components/ui/toast'
import OnboardingPage from '../src/pages/doctor/OnboardingPage'

function open() {
  const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
  render(
    <QueryClientProvider client={client}>
      <ToastProvider>
        <MemoryRouter initialEntries={['/doctor/onboarding']}>
          <OnboardingPage />
        </MemoryRouter>
      </ToastProvider>
    </QueryClientProvider>,
  )
}

describe('OnboardingPage', () => {
  afterEach(() => vi.restoreAllMocks())

  it('saves the first step for a doctor with no profile yet', async () => {
    vi.spyOn(api.doctors, 'getMyProfile').mockRejectedValue(new ApiError(404, 'Doctor profile not found for this user'))
    vi.spyOn(api.doctors, 'getMyCredentials').mockResolvedValue([])
    const save = vi.spyOn(api.doctors, 'updateMyProfile').mockResolvedValue({ id: 'd1', specialties: [], qualifications: [] } as never)
    open()
    fireEvent.change(await screen.findByLabelText('City'), { target: { value: 'Dhaka' } })
    fireEvent.change(screen.getByLabelText('Clinic or hospital'), { target: { value: 'NSU' } })
    fireEvent.change(screen.getByLabelText('Consultation fee (BDT)'), { target: { value: '2000' } })
    fireEvent.change(screen.getByLabelText('Years of experience'), { target: { value: '20' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save and continue' }))
    await waitFor(() => expect(save).toHaveBeenCalled())
    expect(save.mock.calls[0][0]).toMatchObject({ city: 'Dhaka', clinic_name: 'NSU', consultation_fee: 2000, years_experience: 20, qualifications: [], specialty_ids: [] })
  })

  it('starts a doctor with no profile yet on an empty first step, not an error', async () => {
    vi.spyOn(api.doctors, 'getMyProfile').mockRejectedValue(new ApiError(404, 'Doctor profile not found for this user'))
    vi.spyOn(api.doctors, 'getMyCredentials').mockResolvedValue([])
    const client = new QueryClient({ defaultOptions: { queries: { retry: false } } })
    render(
      <QueryClientProvider client={client}>
        <ToastProvider>
          <MemoryRouter initialEntries={['/doctor/onboarding']}>
            <OnboardingPage />
          </MemoryRouter>
        </ToastProvider>
      </QueryClientProvider>,
    )
    await waitFor(() => expect(document.querySelector('[aria-current="step"]')).not.toBeNull())
    expect(document.querySelector('[aria-current="step"]')?.textContent).toMatch(/1/)
    expect(screen.queryByText(/didn.t load/i)).not.toBeInTheDocument()
  })
})
