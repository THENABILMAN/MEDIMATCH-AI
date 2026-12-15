import type { Session, User } from '@supabase/supabase-js'
import React, { createContext, useCallback, useContext, useEffect, useState } from 'react'
import { api, ApiError, type RegisterInput } from '../api/client'
import { supabase } from '../lib/supabase'
import type { UserProfile, UserRole } from '../types'

interface AuthContextType {
  user: User | null
  profile: UserProfile | null
  role: UserRole | null
  session: Session | null
  isLoading: boolean
  login: (email: string, password: string) => Promise<void>
  loginWithGoogle: (asDoctor?: boolean) => Promise<void>
  /** Something about the last sign in the person should know, such as a Google account that stayed a patient */
  notice: string | null
  clearNotice: () => void
  registerPatient: (data: RegisterInput) => Promise<void>
  registerDoctor: (data: RegisterInput) => Promise<void>
  logout: () => Promise<void>
  refreshProfile: () => Promise<void>
}

const AuthContext = createContext<AuthContextType | undefined>(undefined)

// The account type chosen before leaving for Google, kept for the trip there and back
const GOOGLE_ROLE_KEY = 'medimatch.googleRole'

function rememberGoogleRole(role: 'doctor' | null) {
  try {
    if (role) sessionStorage.setItem(GOOGLE_ROLE_KEY, role)
    else sessionStorage.removeItem(GOOGLE_ROLE_KEY)
  } catch {
    // Without storage a Google sign up stays a patient account, as before
  }
}

/** Reads the chosen account type once, so it applies to one sign in only. */
function takeGoogleRole(): string | null {
  try {
    const role = sessionStorage.getItem(GOOGLE_ROLE_KEY)
    sessionStorage.removeItem(GOOGLE_ROLE_KEY)
    return role
  } catch {
    return null
  }
}

export function AuthProvider({ children }: { children: React.ReactNode }) {
  const [user, setUser] = useState<User | null>(null)
  const [session, setSession] = useState<Session | null>(null)
  const [profile, setProfile] = useState<UserProfile | null>(null)
  const [isLoading, setIsLoading] = useState<boolean>(true)

  const [notice, setNotice] = useState<string | null>(null)

  const fetchProfile = useCallback(async () => {
    try {
      let me = await api.auth.getMe()
      // Google cannot carry a role, so a doctor who signed up with it is switched once back here.
      // The profile is set only afterwards, so a doctor never lands on the patient pages first
      if (takeGoogleRole() === 'doctor' && me.role === 'patient') {
        try {
          await api.auth.becomeDoctor()
          me = await api.auth.getMe()
        } catch (error) {
          setNotice(error instanceof Error ? error.message : String(error))
        }
      }
      // This Gmail may have been invited as a chamber assistant or to run a pharmacy. Linking happens here, once a sign in
      if (me.role === 'patient' || me.role === 'assistant' || me.role === 'pharmacy') {
        try {
          const claimed = await api.assistants.claim()
          if (claimed.role !== me.role) me = await api.auth.getMe()
        } catch (error) {
          // Only a refusal is worth saying, such as a Gmail that already has a patient history
          if (error instanceof ApiError && error.status === 409) setNotice(error.message)
        }
      }
      setProfile(me)
    } catch (err) {
      console.warn('Failed to fetch user profile:', err)
      setProfile(null)
    }
  }, [])

  useEffect(() => {
    let active = true

    void supabase.auth.getSession().then(async ({ data: { session: initial } }) => {
      if (!active) return
      setSession(initial)
      setUser(initial?.user ?? null)
      if (initial) await fetchProfile()
      if (active) setIsLoading(false)
    })

    const {
      data: { subscription },
    } = supabase.auth.onAuthStateChange((event, next) => {
      setSession(next)
      setUser(next?.user ?? null)
      if (!next) setProfile(null)
      // Awaiting Supabase calls inside this callback deadlocks its auth lock
      else if (event === 'SIGNED_IN') setTimeout(() => void fetchProfile(), 0)
    })

    return () => {
      active = false
      subscription.unsubscribe()
    }
  }, [fetchProfile])

  const login = useCallback(
    async (email: string, password: string) => {
      const { data, error } = await supabase.auth.signInWithPassword({ email, password })
      if (error) throw new Error(error.message)
      setSession(data.session)
      setUser(data.user)
      await fetchProfile()
    },
    [fetchProfile]
  )

  // Leaves for Google, which sends the browser back with a session Supabase picks up
  const loginWithGoogle = useCallback(async (asDoctor = false) => {
    rememberGoogleRole(asDoctor ? 'doctor' : null)
    const back = asDoctor ? '/register?role=doctor' : '/login'
    const { error } = await supabase.auth.signInWithOAuth({
      provider: 'google',
      options: { redirectTo: `${window.location.origin}${back}`, queryParams: { prompt: 'select_account' } },
    })
    if (error) {
      rememberGoogleRole(null)
      throw new Error(error.message)
    }
  }, [])

  const registerPatient = useCallback(
    async (data: RegisterInput) => {
      await api.auth.registerPatient(data)
      await login(data.email, data.password)
    },
    [login]
  )

  const registerDoctor = useCallback(
    async (data: RegisterInput) => {
      await api.auth.registerDoctor(data)
      await login(data.email, data.password)
    },
    [login]
  )

  const logout = useCallback(async () => {
    await supabase.auth.signOut()
    setUser(null)
    setSession(null)
    setProfile(null)
  }, [])

  // The API profile decides the role; user_metadata is editable by the user
  const role: UserRole | null = profile?.role ?? null

  return (
    <AuthContext.Provider
      value={{
        user,
        profile,
        role,
        session,
        isLoading,
        login,
        loginWithGoogle,
        notice,
        clearNotice: () => setNotice(null),
        registerPatient,
        registerDoctor,
        logout,
        refreshProfile: fetchProfile,
      }}
    >
      {children}
    </AuthContext.Provider>
  )
}

// eslint-disable-next-line react/only-export-components
export function useAuth() {
  const context = useContext(AuthContext)
  if (!context) throw new Error('useAuth must be used within an AuthProvider')
  return context
}
