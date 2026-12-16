import { useTranslation } from 'react-i18next'
import { Link } from 'react-router-dom'
import { Button } from '../components/ui/button'
import { Cloth, motif } from '../components/ui/embroidery'

export default function NotFoundPage() {
  const { t } = useTranslation()
  return (
    <Cloth className="flex flex-1 flex-col items-center justify-center gap-12 px-6 py-16 text-center">
      <div className="h-32 w-64 md:h-48 md:w-[400px]" {...motif({ kind: 'numeral', text: '404' })} />
      <div className="flex flex-col items-center" {...motif({ kind: 'quiet' })}>
        <h1 className="heading-3 md:heading-2">{t('notFound.title')}</h1>
        <p className="prose-width mt-2 body-7">{t('notFound.body')}</p>
        <div className="mt-6 flex flex-wrap justify-center gap-2 text-ink">
          <Button asChild>
            <Link to="/">{t('notFound.home')}</Link>
          </Button>
          <Button asChild variant="secondary">
            <Link to="/doctors">{t('nav.findDoctors')}</Link>
          </Button>
        </div>
      </div>
    </Cloth>
  )
}
