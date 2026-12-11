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
const api = vi.hoisted(() => ({ getMe: vi.fn(), becomeDoctor: vi.fn(), claim: vi.fn() }))
vi.mock('../src/api/client', async (original) => {
  const real = await original<typeof import('../src/api/client')>()
  return {
    ...real,
    api: {
      ...real.api,
      auth: { ...real.api.auth, getMe: api.getMe, becomeDoctor: api.becomeDoctor },
      assistants: { ...real.api.assistants, claim: api.claim },
    },
  }
})
// The account type choice measures itself, which jsdom cannot do
globalThis.ResizeObserver ??= class {
  observe() {}
  unobserve() {}
  disconnect() {}
}

import { AuthProvider, useAuth } from '../src/contexts/AuthContext'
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
    sessionStorage.clear()
    auth.getSession.mockResolvedValue({ data: { session: null } })
    auth.onAuthStateChange.mockReturnValue({ data: { subscription: { unsubscribe: vi.fn() } } })
    auth.signInWithOAuth.mockResolvedValue({ error: null })
    api.claim.mockImplementation(async () => ({ role: 'patient', linked: 0 }))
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

  it('sends a patient who registers back to sign in, with no account type kept', async () => {
    show(<RegisterPage />, '/register')
    fireEvent.click(screen.getByRole('button', { name: 'Continue with Google' }))
    await waitFor(() => expect(auth.signInWithOAuth).toHaveBeenCalledOnce())
    expect(auth.signInWithOAuth.mock.calls[0][0].options.redirectTo).toBe(`${window.location.origin}/login`)
    expect(sessionStorage.getItem('medimatch.googleRole')).toBeNull()
  })

  it('remembers a doctor who registers with Google for the trip there and back', async () => {
    show(<RegisterPage />, '/register?role=doctor')
    expect(screen.getByText(/reviews your details/)).toBeInTheDocument()
    fireEvent.click(screen.getByRole('button', { name: 'Continue with Google' }))
    await waitFor(() => expect(auth.signInWithOAuth).toHaveBeenCalledOnce())
    expect(auth.signInWithOAuth.mock.calls[0][0].options.redirectTo).toBe(
      `${window.location.origin}/register?role=doctor`
    )
    expect(sessionStorage.getItem('medimatch.googleRole')).toBe('doctor')
  })

  it('turns a doctor who came back from Google into a doctor before showing any page', async () => {
    sessionStorage.setItem('medimatch.googleRole', 'doctor')
    auth.getSession.mockResolvedValue({ data: { session: { access_token: 't', user: { id: 'u1' } } } })
    api.getMe
      .mockResolvedValueOnce({ id: 'u1', role: 'patient', full_name: 'Dr. New' })
      .mockResolvedValueOnce({ id: 'u1', role: 'doctor', full_name: 'Dr. New' })
    api.becomeDoctor.mockResolvedValue({})
    show(<Role />)
    expect(await screen.findByText('role: doctor')).toBeInTheDocument()
    expect(api.becomeDoctor).toHaveBeenCalledOnce()
    expect(sessionStorage.getItem('medimatch.googleRole')).toBeNull()
  })

  it('keeps an existing patient a patient and says why', async () => {
    sessionStorage.setItem('medimatch.googleRole', 'doctor')
    auth.getSession.mockResolvedValue({ data: { session: { access_token: 't', user: { id: 'u1' } } } })
    api.getMe.mockResolvedValue({ id: 'u1', role: 'patient', full_name: 'Rima' })
    api.becomeDoctor.mockRejectedValue(new Error('This Google account already has a patient account'))
    show(<Role />)
    expect(await screen.findByText('role: patient')).toBeInTheDocument()
    expect(screen.getByText(/already has a patient account/)).toBeInTheDocument()
  })
})

describe('an invite to be a chamber assistant', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    sessionStorage.clear()
    auth.onAuthStateChange.mockReturnValue({ data: { subscription: { unsubscribe: vi.fn() } } })
    auth.getSession.mockResolvedValue({ data: { session: { access_token: 't', user: { id: 'u1' } } } })
  })

  it('turns a new account invited by a doctor into an assistant at sign in', async () => {
    api.getMe
      .mockResolvedValueOnce({ id: 'u1', role: 'patient', full_name: 'Rina' })
      .mockResolvedValueOnce({ id: 'u1', role: 'assistant', full_name: 'Rina' })
    api.claim.mockResolvedValue({ role: 'assistant', linked: 1 })
    show(<Role />)
    expect(await screen.findByText('role: assistant')).toBeInTheDocument()
    expect(api.claim).toHaveBeenCalledOnce()
  })

  it('keeps a patient with history a patient and says why', async () => {
    const { ApiError } = await import('../src/api/client')
    api.getMe.mockResolvedValue({ id: 'u1', role: 'patient', full_name: 'Rima' })
    api.claim.mockRejectedValue(new ApiError(409, 'This Gmail already has a patient account, so it can’t be an assistant.'))
    show(<Role />)
    expect(await screen.findByText('role: patient')).toBeInTheDocument()
    expect(screen.getByText(/can’t be an assistant/)).toBeInTheDocument()
  })

  it('stays quiet when the check cannot reach the server', async () => {
    api.getMe.mockResolvedValue({ id: 'u1', role: 'patient', full_name: 'Rima' })
    api.claim.mockRejectedValue(new Error('offline'))
    show(<Role />)
    expect(await screen.findByText('role: patient')).toBeInTheDocument()
    expect(screen.queryByText(/offline/)).toBeNull()
  })

  it('never asks for a doctor', async () => {
    api.getMe.mockResolvedValue({ id: 'u1', role: 'doctor', full_name: 'Dr. Rahman' })
    show(<Role />)
    expect(await screen.findByText('role: doctor')).toBeInTheDocument()
    expect(api.claim).not.toHaveBeenCalled()
  })
})

function Role() {
  const { role, isLoading, notice } = useAuth()
  if (isLoading) return null
  return (
    <>
      <p>role: {role}</p>
      {notice && <p>{notice}</p>}
    </>
  )
}
