import type { ReactNode } from 'react'
import { useTranslation } from 'react-i18next'
import { Cloth, motif } from '../ui/embroidery'

/** Sign in and registration: the form on one side, and the stitched face from the home page on the other. */
export function AuthFrame({ children }: { children: ReactNode }) {
  const { t } = useTranslation()
  return (
    <div className="grid flex-1 lg:grid-cols-[minmax(0,5fr)_minmax(0,6fr)]">
      <aside className="hidden lg:block">
        <Cloth className="flex h-full flex-col items-center gap-10 px-12 pt-16">
          <div className="w-full max-w-[480px]" {...motif({ kind: 'quiet' })}>
            <p className="heading-3">{t('auth.panelTitle')}</p>
            <p className="mt-3 body-7">{t('auth.panelBody')}</p>
          </div>
          <div className="mt-auto aspect-[4/5] w-full max-w-[440px]" {...motif({ kind: 'face' })} />
        </Cloth>
      </aside>
      <div className="page-gutter flex items-center py-8 md:py-16">
        <div className="mx-auto w-full max-w-md">{children}</div>
      </div>
    </div>
  )
}
