import { GoogleLogo } from '@phosphor-icons/react'
import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { useAuth } from '../../contexts/AuthContext'
import { Banner } from '../ui/banner'
import { Button } from '../ui/button'

/**
 * Signs in with Google. A new Google account is a patient, unless `asDoctor` is set: then a
 * brand-new account becomes a doctor account waiting for review.
 */
export function GoogleSignIn({ asDoctor = false }: { asDoctor?: boolean }) {
  const { t } = useTranslation()
  const { loginWithGoogle } = useAuth()
  const [leaving, setLeaving] = useState(false)
  const [failed, setFailed] = useState(false)

  async function start() {
    setFailed(false)
    setLeaving(true)
    try {
      // The browser goes to Google next, and comes back signed in
      await loginWithGoogle(asDoctor)
    } catch {
      setFailed(true)
      setLeaving(false)
    }
  }

  return (
    <div className="flex flex-col gap-4">
      {failed && <Banner tone="warning">{t('auth.googleFailed')}</Banner>}
      <Button variant="secondary" loading={leaving} onClick={() => void start()}>
        <GoogleLogo aria-hidden weight="bold" className="size-5" />
        {t('auth.continueWithGoogle')}
      </Button>
      <div className="flex items-center gap-3 text-muted" aria-hidden>
        <span className="h-px flex-1 bg-border" />
        <span className="body-6">{t('auth.orWithEmail')}</span>
        <span className="h-px flex-1 bg-border" />
      </div>
    </div>
  )
}
