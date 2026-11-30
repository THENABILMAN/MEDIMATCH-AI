import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const api = vi.hoisted(() => ({ info: vi.fn() }))
vi.mock('../src/api/client', async (original) => {
  const real = await original<typeof import('../src/api/client')>()
  return { ...real, api: { ...real.api, payments: { ...real.api.payments, info: api.info } } }
})
globalThis.ResizeObserver ??= class {
  observe() {}
  unobserve() {}
  disconnect() {}
}

import { PaymentForm } from '../src/components/domain/payment-form'
import { PaymentStatusLine } from '../src/components/domain/payment-status'
import type { Appointment, Payment } from '../src/types'

function show(node: React.ReactNode) {
  return render(<QueryClientProvider client={new QueryClient()}>{node}</QueryClientProvider>)
}

const INFO = {
  pay_to_number: '019xxxxxxxx',
  methods: ['bkash', 'nagad'],
  deposit_percent: 10,
  patient_refund_percent: 50,
  hold_minutes: 30,
  refund_hours: 24,
}

const base: Appointment = {
  id: 'a1',
  patient_id: 'p',
  doctor_id: 'd',
  status: 'pending_payment',
  created_at: '2030-01-01T00:00:00Z',
  start_time: '2030-01-02T12:00:00Z',
  deposit_bdt: 150,
  hold_expires_at: '2030-01-01T00:30:00Z',
  payment: null,
}

const payment: Payment = {
  id: 'pay1',
  purpose: 'appointment_deposit',
  appointment_id: 'a1',
  amount_bdt: 150,
  method: 'bkash',
  sender_number: '01712345678',
  transaction_id: '8N7A6D5EKL',
  status: 'pending',
  review_note: null,
  reviewed_at: null,
  refund_bdt: null,
  refund_due_by: null,
  refund_transaction_id: null,
  refunded_at: null,
  created_at: '2030-01-01T00:05:00Z',
}

describe('paying by bKash or Nagad', () => {
  beforeEach(() => api.info.mockResolvedValue(INFO))

  it('shows the number and amount to send', async () => {
    show(<PaymentForm amount={150} submitLabel="Send" onSubmit={vi.fn()} />)
    expect(await screen.findByText('019xxxxxxxx')).toBeInTheDocument()
    expect(screen.getByText(/Send exactly ৳150/)).toBeInTheDocument()
  })

  it('refuses a malformed number or transaction ID', async () => {
    const submit = vi.fn()
    show(<PaymentForm amount={150} submitLabel="Send" onSubmit={submit} />)
    fireEvent.change(screen.getByLabelText(/Your bKash number/), { target: { value: '12345' } })
    fireEvent.change(screen.getByLabelText('Transaction ID'), { target: { value: 'ab' } })
    fireEvent.click(screen.getByRole('button', { name: 'Send' }))
    expect(await screen.findByText(/11 digit number/)).toBeInTheDocument()
    expect(screen.getByText(/exactly as your app shows it/)).toBeInTheDocument()
    expect(submit).not.toHaveBeenCalled()
  })

  it('sends the method, number and transaction ID', async () => {
    const submit = vi.fn().mockResolvedValue(undefined)
    show(<PaymentForm amount={150} submitLabel="Send" onSubmit={submit} />)
    fireEvent.click(screen.getByLabelText('Nagad'))
    fireEvent.change(screen.getByLabelText(/Your Nagad number/), { target: { value: '01812345678' } })
    fireEvent.change(screen.getByLabelText('Transaction ID'), { target: { value: '8N7A6D5EKL' } })
    fireEvent.click(screen.getByRole('button', { name: 'Send' }))
    await waitFor(() => expect(submit).toHaveBeenCalledOnce())
    expect(submit.mock.calls[0][0]).toEqual({ method: 'nagad', sender_number: '01812345678', transaction_id: '8N7A6D5EKL' })
  })
})

describe('where a deposit stands', () => {
  it('asks for the deposit while the time is held', () => {
    show(<PaymentStatusLine appointment={base} />)
    expect(screen.getByText(/Pay a deposit of ৳150 by/)).toBeInTheDocument()
  })

  it('shows a payment being checked', () => {
    show(<PaymentStatusLine appointment={{ ...base, payment }} />)
    expect(screen.getByText('Being checked')).toBeInTheDocument()
    expect(screen.getByText(/8N7A6D5EKL/)).toBeInTheDocument()
  })

  it('shows the reason a payment was not accepted', () => {
    show(<PaymentStatusLine appointment={{ ...base, payment: { ...payment, status: 'rejected', review_note: 'No money arrived' } }} />)
    expect(screen.getByText('No money arrived')).toBeInTheDocument()
  })

  it('shows a refund that is due, then one that was sent', () => {
    const verified = { ...payment, status: 'verified' as const, refund_bdt: 75, refund_due_by: '2030-01-02T00:00:00Z' }
    const { unmount } = show(<PaymentStatusLine appointment={{ ...base, status: 'cancelled', payment: verified }} />)
    expect(screen.getByText(/৳75 will be refunded/)).toBeInTheDocument()
    unmount()
    show(
      <PaymentStatusLine
        appointment={{
          ...base,
          status: 'cancelled',
          payment: { ...verified, refunded_at: '2030-01-01T10:00:00Z', refund_transaction_id: 'RF12345678' },
        }}
      />
    )
    expect(screen.getByText(/৳75 refunded, ID RF12345678/)).toBeInTheDocument()
  })

  it('explains a hold that ran out', () => {
    show(<PaymentStatusLine appointment={{ ...base, status: 'cancelled', cancelled_by: 'system', hold_expires_at: null }} />)
    expect(screen.getByText(/released because the deposit was not paid/)).toBeInTheDocument()
  })
})
