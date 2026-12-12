import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { api, ApiError } from '../src/api/client'
import { ToastProvider } from '../src/components/ui/toast'
import OnboardingPage from '../src/pages/doctor/OnboardingPage'

describe('OnboardingPage', () => {
  afterEach(() => vi.restoreAllMocks())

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
