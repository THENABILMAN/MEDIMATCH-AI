import { CaretLeft } from '@phosphor-icons/react'
import { useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, useLocation, useNavigate, useParams } from 'react-router-dom'
import { ApiError } from '../../api/client'
import { useBookSerial, useDoctor, useDoctorDays } from '../../api/hooks'
import { DoctorCardDetailed } from '../../components/domain/doctor-card'
import { isDirectoryListing } from '../../components/domain/doctor-facts'
import { SerialPicker } from '../../components/domain/serial-picker'
import { Banner } from '../../components/ui/banner'
import { Button } from '../../components/ui/button'
import { ConfirmDialog } from '../../components/ui/dialog'
import { EmptyState } from '../../components/ui/empty-state'
import { ErrorState } from '../../components/ui/query-state'
import { Skeleton } from '../../components/ui/skeleton'
import { useToast } from '../../components/ui/toast'
import { useAuth } from '../../contexts/AuthContext'
import { errorMessage } from '../../lib/errors'
import { formatCurrency, formatShortDate, formatTime } from '../../lib/format'
import { useUrlState } from '../../lib/url-state'

function BookingPanel({ doctorId, doctorName, fee }: { doctorId: string; doctorName: string; fee: number }) {
  const { t, i18n } = useTranslation()
  const { user, role } = useAuth()
  const { toast } = useToast()
  const navigate = useNavigate()
  const location = useLocation()
  const { params, set } = useUrlState()
  const days = useDoctorDays(doctorId)
  const book = useBookSerial(doctorId)
  const [confirming, setConfirming] = useState(false)
  const [failure, setFailure] = useState<string | null>(null)

  const chosen = days.data?.find((day) => day.visit_date === params.get('day') && day.serials_left > 0)

  if (days.isPending) {
    return (
      <div role="status">
        <span className="sr-only">{t('common.loading')}</span>
        <div className="flex gap-2">
          {[0, 1, 2, 3].map((item) => (
            <Skeleton key={item} className="h-20 w-16" />
          ))}
        </div>
        <Skeleton className="mt-4 h-24" />
      </div>
    )
  }
  if (days.isError) return <ErrorState error={days.error} onRetry={() => void days.refetch()} />
  if (days.data.length === 0) {
    return (
      <EmptyState
        title={t('booking.noDaysTitle')}
        description={t('booking.noDaysBody')}
        action={
          <Button asChild variant="secondary">
            <Link to="/doctors">{t('booking.otherDoctors')}</Link>
          </Button>
        }
      />
    )
  }

  async function confirmBooking() {
    if (!chosen) return
    setFailure(null)
    try {
      const appointment = await book.mutateAsync(chosen.visit_date)
      toast(
        t('booking.held', {
          doctor: doctorName,
          serial: appointment.serial_no ?? chosen.next_serial,
          date: formatShortDate(chosen.session_start, i18n.language),
        })
      )
      navigate(`/appointments/${appointment.id}/pay`)
    } catch (error) {
      setConfirming(false)
      setFailure(errorMessage(error, t))
      if (error instanceof ApiError && error.status === 409) void days.refetch()
    }
  }

  return (
    <div className="flex flex-col gap-4">
      <SerialPicker
        days={days.data}
        selectedDay={chosen?.visit_date}
        onDayChange={(next) => set({ day: next }, { replace: true })}
      />

      {failure && <Banner tone="warning">{failure}</Banner>}

      {!user ? (
        <Button asChild>
          <Link to="/login" state={{ from: location }}>
            {t('booking.signInToBook')}
          </Link>
        </Button>
      ) : role !== 'patient' ? (
        <Banner>{t('booking.patientsOnly')}</Banner>
      ) : chosen ? (
        <Button onClick={() => setConfirming(true)}>{t('booking.getSerial')}</Button>
      ) : (
        <p aria-live="polite" className="body-6 text-muted">
          {t('booking.pickDay')}
        </p>
      )}

      <ConfirmDialog
        open={confirming}
        onOpenChange={setConfirming}
        destructive={false}
        title={t('booking.confirmTitle')}
        description={
          chosen
            ? t('booking.confirmBody', {
                doctor: doctorName,
                date: formatShortDate(chosen.session_start, i18n.language),
                opens: formatTime(chosen.session_start, i18n.language),
                fee: formatCurrency(fee, i18n.language),
              })
            : ''
        }
        confirmLabel={t('booking.confirm')}
        cancelLabel={t('common.goBack')}
        loading={book.isPending}
        onConfirm={() => void confirmBooking()}
      />
    </div>
  )
}
export default function DoctorDetailPage() {
  const { t } = useTranslation()
  const { id = '' } = useParams()
  const doctor = useDoctor(id)

  return (
    <div className="page-gutter py-6 md:py-8">
      <Button asChild variant="link" size="inline" className="mb-4">
        <Link to="/doctors">
          <CaretLeft aria-hidden className="size-4" />
          {t('booking.backToSearch')}
        </Link>
      </Button>

      {doctor.isPending ? (
        <div role="status">
          <span className="sr-only">{t('common.loading')}</span>
          <Skeleton className="h-14 w-72 max-w-full" />
          <Skeleton className="mt-6 h-48" />
        </div>
      ) : doctor.isError ? (
        doctor.error instanceof ApiError && doctor.error.status === 404 ? (
          <EmptyState title={t('booking.notFoundTitle')} description={t('booking.notFoundBody')} />
        ) : (
          <ErrorState error={doctor.error} onRetry={() => void doctor.refetch()} />
        )
      ) : (
        <div className="grid gap-8 lg:grid-cols-12">
          <DoctorCardDetailed doctor={doctor.data} className="lg:col-span-7" />
          <aside aria-labelledby="booking-title" className="min-w-0 lg:col-span-5">
            <div className="rounded-xl border border-border bg-surface p-4 md:p-6 lg:sticky lg:top-[72px]">
              <h2 id="booking-title" className="mb-4 title-2">
                {t('booking.title')}
              </h2>
              {isDirectoryListing(doctor.data) ? (
                <p data-testid="contact-to-book" className="body-3">
                  {t('booking.directoryBody')}
                </p>
              ) : (
                <BookingPanel
                  doctorId={doctor.data.id}
                  doctorName={doctor.data.full_name ?? ''}
                  fee={doctor.data.consultation_fee ?? 0}
                />
              )}
            </div>
          </aside>
        </div>
      )}
    </div>
  )
}
