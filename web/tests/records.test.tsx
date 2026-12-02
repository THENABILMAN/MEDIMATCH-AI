import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor, within } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const api = vi.hoisted(() => ({ patient: vi.fn(), create: vi.fn(), send: vi.fn(), get: vi.fn() }))
vi.mock('../src/api/client', async (original) => {
  const real = await original<typeof import('../src/api/client')>()
  return {
    ...real,
    api: { ...real.api, records: { ...real.api.records, patient: api.patient, create: api.create, send: api.send, get: api.get } },
  }
})
globalThis.ResizeObserver ??= class {
  observe() {}
  unobserve() {}
  disconnect() {}
}

import { RecordDocument } from '../src/components/domain/record-document'
import { ToastProvider } from '../src/components/ui/toast'
import { TooltipProvider } from '../src/components/ui/tooltip'
import RecordEditorPage from '../src/pages/doctor/RecordEditorPage'
import type { MedicalRecord, PatientDetail } from '../src/types'

function show(node: React.ReactNode, path = '/') {
  return render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <ToastProvider>
        <TooltipProvider>
          <MemoryRouter initialEntries={[path]}>
            <Routes>
              <Route path="/doctor/records/new" element={node} />
              <Route path="/doctor/records/:id" element={node} />
              <Route path="*" element={node} />
            </Routes>
          </MemoryRouter>
        </TooltipProvider>
      </ToastProvider>
    </QueryClientProvider>
  )
}

const record: MedicalRecord = {
  id: 'r1',
  status: 'sent',
  doctor: {
    id: 'd1',
    full_name: 'Dr. Tanvir Hasan',
    specialties: ['Neurology'],
    qualifications: ['MBBS', 'FCPS'],
    clinic_name: 'Square Hospital',
    city: 'Dhaka',
    bmdc_number: 'A12345',
  },
  patient: { id: 'p1', full_name: 'Rima Akter' },
  appointment_id: null,
  visit_time: null,
  diagnosis: 'Most likely a migraine',
  medicines: [{ name: 'Napa 500 mg', dose: '1 tablet', frequency: '1+0+1', duration: '5 days', instructions: 'After meals' }],
  tests: [{ name: 'CBC', note: '' }],
  advice: 'Rest and drink water.',
  follow_up_date: null,
  sent_at: '2030-01-02T10:00:00Z',
  read_at: null,
  replaces_id: null,
  replaced_by_id: null,
  created_at: '2030-01-02T09:00:00Z',
  updated_at: null,
  reports: [],
}

const detail: PatientDetail = {
  patient: {
    id: 'p1',
    full_name: 'Rima Akter',
    phone: null,
    visits: 1,
    last_visit: null,
    next_visit: null,
    records: 0,
    new_reports: 0,
  },
  visits: [{ appointment_id: 'a1', status: 'booked', start_time: '2030-01-05T10:00:00Z' }],
  records: [],
}

describe('a record as the patient reads it', () => {
  it('shows the doctor, the medicines with how to take them, tests and advice', () => {
    show(<RecordDocument record={record} recordPath={(id) => `/records/${id}`} />)
    expect(screen.getByText('Dr. Tanvir Hasan')).toBeInTheDocument()
    expect(screen.getByText('BMDC A12345')).toBeInTheDocument()
    expect(screen.getByText('Napa 500 mg')).toBeInTheDocument()
    expect(screen.getByText('1 tablet · 1+0+1 · 5 days')).toBeInTheDocument()
    expect(screen.getByText('After meals')).toBeInTheDocument()
    expect(screen.getByText('CBC')).toBeInTheDocument()
    expect(screen.getByText('Rest and drink water.')).toBeInTheDocument()
    expect(screen.queryByText('Private note')).not.toBeInTheDocument()
  })

  it('points to the correction when the doctor replaced it', () => {
    show(<RecordDocument record={{ ...record, replaced_by_id: 'r2' }} recordPath={(id) => `/records/${id}`} />)
    expect(screen.getByText('Open the corrected version')).toHaveAttribute('href', '/records/r2')
  })

  it('shows the private note only when the doctor is reading', () => {
    show(<RecordDocument record={{ ...record, private_note: 'Ask about sleep' }} recordPath={(id) => id} />)
    expect(screen.getByText('Ask about sleep')).toBeInTheDocument()
  })
})

describe('a doctor writing a record', () => {
  beforeEach(() => {
    api.patient.mockResolvedValue(detail)
    api.create.mockImplementation((data) => Promise.resolve({ ...record, ...data, id: 'new1', status: 'draft', sent_at: null }))
    api.send.mockResolvedValue(record)
  })

  it('saves the medicines and tests, then sends after confirming', async () => {
    show(<RecordEditorPage />, '/doctor/records/new?patient=p1&appointment=a1')
    const name = await screen.findByLabelText('Medicine')
    fireEvent.change(name, { target: { value: 'Napa 500 mg' } })
    fireEvent.change(screen.getByLabelText('How often'), { target: { value: '1+0+1' } })
    fireEvent.click(screen.getByRole('button', { name: 'CBC' }))
    fireEvent.click(screen.getByRole('button', { name: 'Send to patient' }))

    const dialog = await screen.findByRole('dialog')
    expect(within(dialog).getByText('Send this to Rima Akter?')).toBeInTheDocument()
    fireEvent.click(within(dialog).getByRole('button', { name: 'Send to patient' }))

    await waitFor(() => expect(api.send).toHaveBeenCalledWith('new1'))
    const sent = api.create.mock.calls[0][0]
    expect(sent.patient_id).toBe('p1')
    expect(sent.appointment_id).toBe('a1')
    expect(sent.medicines).toEqual([{ name: 'Napa 500 mg', dose: '', frequency: '1+0+1', duration: '', instructions: '' }])
    expect(sent.tests).toEqual([{ name: 'CBC', note: '' }])
  })

  it('asks for a name before saving a medicine with only a dose', async () => {
    show(<RecordEditorPage />, '/doctor/records/new?patient=p1')
    fireEvent.change(await screen.findByLabelText('Dose'), { target: { value: '1 tablet' } })
    fireEvent.click(screen.getByRole('button', { name: 'Save draft' }))
    expect(await screen.findByText(/Give every medicine a name/)).toBeInTheDocument()
    expect(api.create).not.toHaveBeenCalled()
  })

  it('opens a sent record read only, with a way to correct it', async () => {
    api.get.mockResolvedValue(record)
    show(<RecordEditorPage />, '/doctor/records/r1')
    expect(await screen.findByText('Sent record')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Send a correction' })).toBeInTheDocument()
    expect(screen.queryByRole('button', { name: 'Save draft' })).not.toBeInTheDocument()
  })
})
