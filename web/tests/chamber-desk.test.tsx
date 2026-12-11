import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { fireEvent, render, screen, waitFor } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'

const api = vi.hoisted(() => ({ messages: vi.fn(), send: vi.fn() }))
vi.mock('../src/api/client', async (original) => {
  const real = await original<typeof import('../src/api/client')>()
  return { ...real, api: { ...real.api, desk: { ...real.api.desk, messages: api.messages, send: api.send } } }
})

import { ChamberStatusLine } from '../src/components/domain/chamber-status'
import { DeskChat } from '../src/components/domain/desk-chat'
import { ToastProvider } from '../src/components/ui/toast'
import type { Appointment, DeskMessage } from '../src/types'

function show(node: React.ReactNode) {
  return render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <ToastProvider>
        <MemoryRouter>{node}</MemoryRouter>
      </ToastProvider>
    </QueryClientProvider>
  )
}

const appointment: Appointment = {
  id: 'a1',
  patient_id: 'p1',
  doctor_id: 'd1',
  status: 'booked',
  serial_no: 4,
  created_at: '2026-12-10T04:00:00Z',
}

const messages: DeskMessage[] = [
  { id: 'm1', thread_id: 't1', sender_role: 'notice', sender_name: null, body: 'The doctor is on a break.', created_at: '2026-12-10T09:00:00Z' },
  { id: 'm2', thread_id: 't1', sender_role: 'patient', sender_name: 'Karim', body: 'Should I still come?', created_at: '2026-12-10T09:01:00Z' },
]

describe('the chamber status a patient sees', () => {
  it('says the doctor is on a break and when they are back, with the delay and note', () => {
    show(
      <ChamberStatusLine
        appointment={{
          ...appointment,
          chamber_status: 'on_break',
          back_at: '2026-12-10T11:30:00Z',
          delay_minutes: 20,
          chamber_note: 'Tea break',
        }}
      />
    )
    expect(screen.getByText('On a break')).toBeInTheDocument()
    expect(screen.getByText(/back about 5:30 pm\. Running 20 minutes late\. Tea break/i)).toBeInTheDocument()
  })

  it('says nothing before the day has news', () => {
    const { container } = show(<ChamberStatusLine appointment={{ ...appointment, chamber_status: 'not_started' }} />)
    expect(container.textContent).toBe('')
  })

  it('says nothing on a visit that is over', () => {
    const { container } = show(
      <ChamberStatusLine appointment={{ ...appointment, status: 'completed', chamber_status: 'in_chamber' }} />
    )
    expect(container.textContent).toBe('')
  })
})

describe('the chat with the chamber', () => {
  beforeEach(() => {
    vi.clearAllMocks()
    api.messages.mockResolvedValue(messages)
  })

  it('shows notices and messages, and sends one', async () => {
    api.send.mockResolvedValue({ ...messages[1], id: 'm3', sender_role: 'assistant', sender_name: 'Rina', body: 'Yes, come at 6.' })
    show(<DeskChat threadId="t1" side="desk" title="Chat with Karim" />)
    expect(await screen.findByText('The doctor is on a break.')).toBeInTheDocument()
    expect(screen.getByText('Should I still come?')).toBeInTheDocument()
    fireEvent.change(screen.getByRole('textbox', { name: 'Message' }), { target: { value: 'Yes, come at 6.' } })
    fireEvent.click(screen.getByRole('button', { name: 'Send' }))
    await waitFor(() => expect(api.send).toHaveBeenCalledWith('t1', 'Yes, come at 6.'))
    expect(await screen.findByText('Yes, come at 6.')).toBeInTheDocument()
  })

  it('lets the doctor read without writing', async () => {
    show(<DeskChat threadId="t1" side="desk" readOnly title="Chat with Karim" />)
    expect(await screen.findByText('Should I still come?')).toBeInTheDocument()
    expect(screen.queryByRole('textbox')).toBeNull()
    expect(screen.getByText(/You can read this chat/)).toBeInTheDocument()
  })
})
