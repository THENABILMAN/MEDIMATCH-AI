import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import { render, screen } from '@testing-library/react'
import { MemoryRouter, Route, Routes } from 'react-router-dom'
import { beforeEach, describe, expect, it, vi } from 'vitest'
import { api } from '../src/api/client'
import { ToastProvider } from '../src/components/ui/toast'
import { TooltipProvider } from '../src/components/ui/tooltip'
import PrescriptionPage from '../src/pages/patient/PrescriptionPage'
import type { PharmacyMedicine, ReadLine } from '../src/types'

const napa: PharmacyMedicine = { id: 'm1', name: 'Napa', strength: '500 mg', form: 'Tablet', price_bdt: 1.2, in_stock: true }
const line = (changes: Partial<ReadLine>): ReadLine => ({
  written: 'Tab. Napa 500 mg', name: 'Napa', strength: '500 mg', form: 'Tab.', dose: '1+1+1', duration: '5 days',
  match: 'sure', options: [napa], quantity: 15, ...changes,
})

function show(lines: ReadLine[]) {
  vi.spyOn(api.medicines, 'prescription').mockResolvedValue({ id: 'rx1', created_at: '2026-12-12T05:00:00Z', was_read: true, lines })
  render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <ToastProvider>
        <TooltipProvider>
          <MemoryRouter initialEntries={['/medicines/prescriptions/rx1']}>
            <Routes>
              <Route path="/medicines/prescriptions/:prescriptionId" element={<PrescriptionPage />} />
            </Routes>
          </MemoryRouter>
        </TooltipProvider>
      </ToastProvider>
    </QueryClientProvider>
  )
}

describe('checking what was read from a prescription', () => {
  beforeEach(() => {
    vi.restoreAllMocks()
    vi.spyOn(api.medicines, 'prescriptionUrl').mockResolvedValue({ url: 'about:blank' })
    vi.spyOn(api.medicines, 'cart').mockResolvedValue({
      pharmacy: null, items: [], subtotal_bdt: 0, delivery_fee_bdt: 0, total_bdt: 0, has_prescription: false,
    })
  })

  it('chooses an exact match for the patient', async () => {
    show([line({})])
    expect(await screen.findByRole('radio', { name: /Napa 500 mg/ })).toBeChecked()
    expect(screen.getByRole('button', { name: 'Add 1 medicine to cart' })).toBeEnabled()
  })

  it('never chooses a medicine that is not an exact match', async () => {
    show([line({ match: 'check' })])
    expect(await screen.findByRole('radio', { name: /Napa 500 mg/ })).not.toBeChecked()
    expect(screen.getByText('1 medicine still needs your choice.')).toBeInTheDocument()
    expect(screen.getByRole('button', { name: 'Choose a medicine to add' })).toBeDisabled()
  })

  it('does not choose a medicine that is out of stock', async () => {
    show([line({ options: [{ ...napa, in_stock: false }] })])
    expect(await screen.findByRole('radio', { name: /Napa 500 mg/ })).toBeDisabled()
    expect(screen.getByText('1 medicine still needs your choice.')).toBeInTheDocument()
  })

  it('says when the dose was not clear', async () => {
    show([line({ quantity: null })])
    expect(await screen.findByText('The dose was not clear. Enter how many you need.')).toBeInTheDocument()
  })
})
