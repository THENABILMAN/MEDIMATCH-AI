import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const auth = vi.hoisted(() => ({
  getSession: vi.fn(),
  onAuthStateChange: vi.fn(),
  signInWithOAuth: vi.fn(),
}))
vi.mock('../src/lib/supabase', () => ({ supabase: { auth } }))
// The account type choice measures itself, which jsdom cannot do
globalThis.ResizeObserver ??= class {
  observe() {}
  unobserve() {}
  disconnect() {}
}

import { AuthProvider } from '../src/contexts/AuthContext'
import LoginPage from '../src/pages/auth/LoginPage'
import RegisterPage from '../src/pages/auth/RegisterPage'

function show(page: React.ReactNode, at = '/login') {
  return render(
    <QueryClientProvider client={new QueryClient()}>
      <MemoryRouter initialEntries={[at]}>
        <AuthProvider>{page}</AuthProvider>
      </MemoryRouter>
    </QueryClientProvider>
  )
}

describe('Continue with Google', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    auth.getSession.mockResolvedValue({ data: { session: null } })
    auth.onAuthStateChange.mockReturnValue({ data: { subscription: { unsubscribe: vi.fn() } } })
    auth.signInWithOAuth.mockResolvedValue({ error: null })
  })

  it('sends the patient to Google and back to sign in', async () => {
    show(<LoginPage />)
    fireEvent.click(screen.getByRole('button', { name: 'Continue with Google' }))
    await waitFor(() => expect(auth.signInWithOAuth).toHaveBeenCalledOnce())
    const request = auth.signInWithOAuth.mock.calls[0][0]
    expect(request.provider).toBe('google')
    expect(request.options.redirectTo).toBe(`${window.location.origin}/login`)
  })

  it('says so when Google cannot be reached', async () => {
    auth.signInWithOAuth.mockResolvedValue({ error: { message: 'provider is not enabled' } })
    show(<LoginPage />)
    fireEvent.click(screen.getByRole('button', { name: 'Continue with Google' }))
    expect(await screen.findByText(/Google sign in didn’t finish/)).toBeInTheDocument()
  })

  it('says so when the patient comes back from Google without signing in', () => {
    show(<LoginPage />, '/login?error=access_denied&error_description=The+user+cancelled')
    expect(screen.getByText(/Google sign in didn’t finish/)).toBeInTheDocument()
  })

  it('is offered to patients who register, but not to doctors', () => {
    const { unmount } = show(<RegisterPage />, '/register')
    expect(screen.getByRole('button', { name: 'Continue with Google' })).toBeInTheDocument()
    unmount()
    show(<RegisterPage />, '/register?role=doctor')
    expect(screen.queryByRole('button', { name: 'Continue with Google' })).not.toBeInTheDocument()
    expect(screen.getByText(/Doctors register with email/)).toBeInTheDocument()
  })
})
