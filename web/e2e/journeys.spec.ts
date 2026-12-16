import { expect, test, type Page } from '@playwright/test'
import { setup, trackProblems } from './support/mock-backend'
import { CRISIS_REPLY, EMERGENCY_REPLY } from './support/fixtures'

test('patient goes from chat to recommendations to a booking', async ({ page }) => {
  const problems = trackProblems(page)
  await setup(page)
  await page.goto('/chat')

  await page.getByLabel('Describe your symptoms').fill('Headache and dizziness')
  await page.getByRole('button', { name: 'Send' }).click()
  await page.getByRole('button', { name: '2 to 3 days' }).click()

  const first = page.getByTestId('recommendation').first()
  await expect(first).toContainText('Dr. Kazi Ahmed')
  await expect(first).toContainText('Why this match:')
  await first.getByRole('link', { name: 'View and Book' }).click()

  await expect(page).toHaveURL(/\/doctors\/d1/)
  // The next day with a place is already chosen
  await expect(page.getByRole('radiogroup', { name: 'Choose a day' }).getByRole('radio').first()).toBeChecked()
  // The patient already holds serial 1 that day, so they are offered the next one
  await expect(page.getByText('Serial 2', { exact: true })).toBeVisible()
  await page.getByRole('button', { name: 'Get serial' }).click()
  await page.getByRole('button', { name: 'Confirm Booking' }).click()

  // The serial is held while the 10% deposit is paid by bKash or Nagad
  await expect(page).toHaveURL(/\/appointments\/[^/]+\/pay/)
  await expect(page.getByText('019xxxxxxxx')).toBeVisible()
  await page.getByLabel('Nagad').click()
  await page.getByLabel('Your Nagad number').fill('01812345678')
  await page.getByLabel('Transaction ID').fill('8n7a6d5ekl')
  await page.getByRole('button', { name: 'Send for checking' }).click()

  await expect(page).toHaveURL(/\/appointments$/)
  const row = page.getByRole('main').getByRole('listitem').filter({ hasText: 'Being checked' })
  await expect(row).toContainText('Dr. Kazi Ahmed')
  await expect(row).toContainText('8N7A6D5EKL')
  expect(problems).toEqual([])
})

test('an admin verifies a deposit, then records a refund', async ({ page }) => {
  const problems = trackProblems(page)
  const backend = await setup(page, { role: 'admin' })
  const payment = backend.newPayment({ method: 'bkash', sender_number: '01712345678', transaction_id: 'TX12345678' }, 150, 'a1')
  backend.payments.push(payment)
  await page.goto('/admin/payments')

  await expect(page.getByRole('cell', { name: 'TX12345678 bKash · 01712345678' })).toBeVisible()
  await page.getByRole('button', { name: 'Verify' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Verify' }).click()
  await expect(page.getByText('Nothing to check')).toBeVisible()
  expect(payment.status).toBe('verified')

  payment.refund_bdt = 75
  payment.refund_due_by = new Date(Date.now() + 86400000).toISOString()
  await page.getByRole('tab', { name: 'Refunds due' }).click()
  await page.getByRole('button', { name: 'Record refund' }).click()
  await page.getByRole('dialog').getByLabel('Refund transaction ID').fill('rf1234567')
  await page.getByRole('dialog').getByRole('button', { name: 'Record refund' }).click()
  await expect(page.getByText('No refunds due')).toBeVisible()
  expect(payment.refund_transaction_id).toBe('RF1234567')
  expect(problems).toEqual([])
})

test('doctor saves a profile and uploads credentials, and can resume', async ({ page }) => {
  const problems = trackProblems(page)
  const backend = await setup(page, { role: 'doctor', emptyDoctorProfile: true, doctorStatus: 'pending' })
  await page.goto('/doctor/onboarding')

  await page.getByLabel('Clinic or Hospital').fill('Square Hospital')
  await page.getByLabel('Consultation Fee (BDT)').fill('1500')
  await page.getByLabel('Years of Experience').fill('12')
  await page.getByRole('button', { name: 'Save and Continue' }).click()
  await expect(page).toHaveURL(/step=clinical/)
  await expect.poll(() => backend.mine.clinic_name).toBe('Square Hospital')

  // Validation stays on the step and keeps what was typed
  await page.getByRole('button', { name: 'Save and Continue' }).click()
  await expect(page.getByText('Choose at least one specialty.')).toBeVisible()

  await page.getByLabel('Neurology').click()
  await page.getByLabel('Qualifications').fill('MBBS, FCPS (Medicine)')
  await page.getByLabel('Clinical Background').fill('I treat adults with migraine, seizures and long-term nerve conditions.')
  await page.getByRole('button', { name: 'Save and Continue' }).click()
  await expect(page).toHaveURL(/step=documents/)

  await page.getByLabel('Choose File').setInputFiles({ name: 'bmdc.pdf', mimeType: 'application/pdf', buffer: Buffer.from('%PDF') })
  await expect(page.getByText('Your document was uploaded.').first()).toBeVisible()
  await expect(page.getByRole('button', { name: 'Open BMDC Registration' })).toBeVisible()

  await page.reload()
  await expect(page.getByRole('button', { name: 'Finish Setup' })).toBeVisible()
  await page.getByRole('button', { name: 'Finish Setup' }).click()
  await expect(page).toHaveURL(/\/doctor\/verification/)
  expect(problems).toEqual([])
})

test('an unsupported credential file is refused before uploading', async ({ page }) => {
  await setup(page, { role: 'doctor' })
  await page.goto('/doctor/credentials')
  await page.getByLabel('Choose File').setInputFiles({ name: 'notes.txt', mimeType: 'text/plain', buffer: Buffer.from('x') })
  await expect(page.getByText('That file type isn’t supported.', { exact: false })).toBeVisible()
})

test('admin approves a doctor and rejection requires a reason', async ({ page }) => {
  const problems = trackProblems(page)
  const backend = await setup(page, { role: 'admin' })
  await page.goto('/admin/queue')

  await page.getByRole('link', { name: /Dr. Zubaida Pending/i }).click()
  await expect(page).toHaveURL(/doctor=p2/)
  await page.getByRole('button', { name: 'Reject' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Reject' }).click()
  await expect(page.getByText('Write a reason of at least 10 characters.')).toBeVisible()
  await page.getByLabel('Reason').fill('The certificate is not readable.')
  await page.getByRole('dialog').getByRole('button', { name: 'Reject' }).click()
  await expect(page.getByText('Dr. Zubaida Pending was rejected.').first()).toBeVisible()

  await page.getByRole('link', { name: /Dr. Jamil Pending/i }).click()
  await page.getByRole('button', { name: 'Approve' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Approve' }).click()
  await expect(page.getByText('Dr. Jamil Pending was approved.').first()).toBeVisible()
  expect(backend.pending[0].verification_status).toBe('approved')
  await expect(page.getByRole('heading', { name: 'Nothing to Review' })).toBeVisible()
  expect(problems).toEqual([])
})

test.describe('emergency messages', () => {
  test('appear verbatim, with a tel link and nothing softened or beneath them', async ({ page }) => {
    await setup(page)
    await page.goto('/chat')
    await page.getByLabel('Describe your symptoms').fill('I have chest pain')
    await page.getByRole('button', { name: 'Send' }).click()

    const notice = page.getByTestId('emergency-notice')
    await expect(notice).toBeVisible()
    await expect(notice.getByText('Please call 999 immediately', { exact: false })).toBeVisible()
    expect(await notice.locator('p').nth(1).evaluate((node) => node.textContent)).toBe(EMERGENCY_REPLY)
    await expect(notice.getByRole('link', { name: 'Call 999 Now' })).toHaveAttribute('href', 'tel:999')
    await expect(notice.getByRole('button')).toHaveCount(0)
    await expect(page.getByTestId('recommendation')).toHaveCount(0)
  })

  test('survive a reload', async ({ page }) => {
    const backend = await setup(page)
    await page.goto('/chat')
    await expect(page.getByRole('heading', { name: 'Symptom Assistant' })).toBeVisible()
    await expect.poll(() => backend.messages.length).toBeGreaterThan(0)
    backend.messages.push({
      id: 'e1',
      conversation_id: 'conv-1',
      sender: 'assistant',
      content: EMERGENCY_REPLY,
      created_at: new Date().toISOString(),
      metadata: { is_emergency: true, recommendations: [] },
    })
    await page.reload()
    await expect(page.getByTestId('emergency-notice')).toBeVisible()
  })
})

test('search filters live in the URL and the Back button restores them', async ({ page }) => {
  await setup(page)
  await page.goto('/doctors')
  await page.getByLabel('City').fill('Chattogram')
  await page.getByLabel('City').press('Enter')
  await expect(page).toHaveURL(/city=Chattogram/)
  await expect(page.getByRole('heading', { name: 'Dr. Samira Rahman' })).toBeVisible()
  await expect(page.getByRole('heading', { name: 'Dr. Kazi Ahmed' })).toHaveCount(0)

  await page.getByRole('heading', { name: 'Dr. Samira Rahman' }).click()
  await expect(page).toHaveURL(/\/doctors\/d4/)
  await page.goBack()
  await expect(page).toHaveURL(/city=Chattogram/)
  await expect(page.getByLabel('City')).toHaveValue('Chattogram')
})

test('a day that fills up meanwhile is explained and shown as full', async ({ page }) => {
  const backend = await setup(page)
  await page.goto('/doctors/d2')
  const days = page.getByRole('radiogroup', { name: 'Choose a day' }).getByRole('radio')
  await days.first().click()
  await page.getByRole('button', { name: 'Get serial' }).click()
  backend.days.d2[0].serials_left = 0
  await page.getByRole('button', { name: 'Confirm Booking' }).click()
  await expect(page.getByText('All serials for that day are taken')).toBeVisible()
  await expect(days.first()).toBeDisabled()
  await expect(page.getByRole('button', { name: 'Get serial' })).toHaveCount(0)
})

test('booking keeps the chosen day when the network fails', async ({ page }) => {
  await setup(page)
  await page.goto('/doctors/d1')
  await page.getByRole('radiogroup', { name: 'Choose a day' }).getByRole('radio').first().click()
  await page.getByRole('button', { name: 'Get serial' }).click()
  await page.route('http://api.test/appointments', (route) => route.abort())
  await page.getByRole('button', { name: 'Confirm Booking' }).click()
  await expect(page.getByText('We couldn’t reach the server.', { exact: false })).toBeVisible()
  await expect(page).toHaveURL(/day=/)
})

test('a chat message that fails offline can be retried without retyping', async ({ page }) => {
  await setup(page)
  await page.goto('/chat')
  await expect(page.getByTestId('ai-disclaimer')).toBeVisible()
  await expect(page.getByText('Hello! I am your Chikitsync Assistant.', { exact: false })).toBeVisible()

  await page.route('http://api.test/chat/conversations/conv-1/messages', (route) => route.abort())
  await page.getByLabel('Describe your symptoms').fill('Headache for two days')
  await page.getByRole('button', { name: 'Send' }).click()

  await expect(page.getByText('Your Message Wasn’t Sent')).toBeVisible()
  await expect(page.getByText('If this is an emergency, call 999 now.')).toBeVisible()
  await page.unroute('http://api.test/chat/conversations/conv-1/messages')
  await page.getByRole('button', { name: 'Try Again' }).click()
  await expect(page.getByRole('button', { name: '2 to 3 days' })).toBeVisible()
  await expect(page.getByText('Headache for two days')).toHaveCount(1)
})

test('slow responses show designed loading states', async ({ page }) => {
  const backend = await setup(page)
  backend.delayMs = 1500
  await page.goto('/doctors')
  await expect(page.getByRole('status').first()).toBeVisible()
  await expect(page.getByRole('heading', { name: 'Dr. Kazi Ahmed' })).toBeVisible({ timeout: 8000 })

  await page.goto('/chat')
  await page.getByLabel('Describe your symptoms').fill('Headache')
  await page.getByRole('button', { name: 'Send' }).click()
  await expect(page.getByText('Finding the right question to ask…')).toBeVisible()
  await expect(page.getByRole('button', { name: 'Since today' })).toBeVisible({ timeout: 8000 })
})

test('failed page data offers a retry', async ({ page }) => {
  await setup(page)
  await page.route('http://api.test/doctors/search*', (route) => route.abort())
  await page.goto('/doctors')
  await expect(page.getByRole('heading', { name: 'You Appear to Be Offline' })).toBeVisible({ timeout: 10000 })
  await page.unroute('http://api.test/doctors/search*')
  await page.getByRole('button', { name: 'Try Again' }).click()
  await expect(page.getByRole('heading', { name: 'Dr. Kazi Ahmed' })).toBeVisible()
})

test('a doctor sets the days they sit and closes a date', async ({ page }) => {
  const backend = await setup(page, { role: 'doctor' })
  await page.goto('/doctor/availability')
  await expect(page.getByRole('checkbox', { name: 'Saturday' })).toBeChecked()

  await page.getByRole('checkbox', { name: 'Tuesday' }).click()
  await page.getByLabel('Opens at, Tuesday').fill('17:30')
  await page.getByLabel('Most serials, Tuesday').fill('25')
  await page.getByRole('button', { name: 'Save weekly plan' }).click()
  await expect(page.getByText('Weekly plan saved.').first()).toBeVisible()
  expect(backend.schedule.days).toContainEqual({ weekday: 2, start_time: '17:30', max_serials: 25, minutes_per_patient: 10 })

  const day = backend.days.d0[1].visit_date
  await page.getByLabel('Date', { exact: true }).fill(day)
  await page.getByLabel('Reason').fill('Eid holiday')
  await page.getByRole('button', { name: 'Close this date' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Close this date' }).click()
  await expect(page.getByText('Eid holiday')).toBeVisible()
  // The patient who had a serial that day is cancelled
  expect(backend.appointments[0].status).toBe('cancelled')
})

test('a doctor works through today in serial order', async ({ page }) => {
  const backend = await setup(page, { role: 'doctor' })
  const visit = backend.appointments[0]
  visit.session_start = new Date(Date.now() - 3600000).toISOString()
  visit.visit_date = new Date(Date.now() + 6 * 3600000).toISOString().slice(0, 10)
  const second = { ...visit, id: 'appt-second', serial_no: 2, patient: { id: 'p2', full_name: 'Second Patient' } }
  backend.appointments.push(second)
  await page.goto('/doctor/appointments')

  const first = page.getByRole('listitem').filter({ hasText: 'Demo Patient Karim' })
  await expect(first).toContainText('Serial 1')
  await first.getByRole('button', { name: 'Seen' }).click()
  await expect(page.getByText('Marked as seen.').first()).toBeVisible()
  expect(visit.status).toBe('completed')

  await page.getByRole('listitem').filter({ hasText: 'Second Patient' }).getByRole('button', { name: 'Didn’t come' }).click()
  expect(second.status).toBe('no_show')
})

test('patient can delete chat history and close their account', async ({ page }) => {
  await setup(page)
  await page.goto('/account')
  await page.getByRole('button', { name: 'Delete Chat History' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Delete Chat History' }).click()
  await expect(page.getByText('Your chat history was deleted.').first()).toBeVisible()

  await page.getByRole('button', { name: 'Close Account' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Close Account' }).click()
  await expect(page).toHaveURL('/')
  await expect(page.getByRole('link', { name: 'Sign In' })).toBeVisible()
})

test('the language switch changes the interface and survives a reload', async ({ page }) => {
  await setup(page, { signedIn: false })
  await page.goto('/')
  await page.getByRole('button', { name: 'বাংলা' }).click()
  await expect(page.locator('html')).toHaveAttribute('lang', 'bn')
  await expect(page.getByRole('link', { name: 'ডাক্তার খুঁজুন' }).first()).toBeVisible()
  await page.reload()
  await expect(page.locator('html')).toHaveAttribute('lang', 'bn')
  await page.getByRole('button', { name: 'English' }).click()
  await expect(page.locator('html')).toHaveAttribute('lang', 'en')
})

test('the queue moves by itself while a patient waits', async ({ page }) => {
  await page.clock.install()
  const backend = await setup(page)
  backend.startQueue(2)
  await page.goto('/appointments')
  await expect(page.getByText('2 more patients, then you')).toBeVisible()
  await expect(page.getByTestId('queue')).toBeVisible()
  backend.startQueue(1)
  await page.clock.runFor(16_000)
  await expect(page.getByText('1 more patient, then you')).toBeVisible()
  backend.startQueue(0)
  await page.clock.runFor(16_000)
  await expect(page.getByText('It is your turn', { exact: true })).toBeVisible()
})

test('the notes beside the chat fill in, and name a condition only at the end', async ({ page }) => {
  await page.setViewportSize({ width: 1440, height: 900 })
  await setup(page)
  await page.goto('/chat')
  const notes = page.getByRole('complementary', { name: 'What Medi knows so far' })
  await expect(notes).toContainText('sews a petal of this flower')
  await page.getByLabel('Describe your symptoms').fill('Headache and dizziness')
  await page.getByRole('button', { name: 'Send' }).click()
  await expect(notes.getByRole('listitem')).toHaveText(['headache', 'dizziness'])
  await expect(notes).not.toContainText('Most likely')
  await page.getByRole('button', { name: '2 to 3 days' }).click()
  await expect(notes).toContainText('Most likely: Migraine')
  await expect(notes).toContainText('A doctor needs to confirm it.')
})

test('a first message typed on the home page reaches the chat', async ({ page }) => {
  await setup(page)
  await page.goto('/')
  await page.getByLabel('What are you feeling?').first().fill('Headache since yesterday')
  await page.getByRole('button', { name: 'Find my doctor' }).first().click()
  await expect(page.locator('#chat-input')).toHaveValue('Headache since yesterday')
  expect(page.url()).not.toContain('Headache')
})

test('a doctor sees no invented price, chooses a plan and sees what is owed', async ({ page }) => {
  const backend = await setup(page, { role: 'doctor' })
  await page.goto('/doctor/billing')
  await expect(page.getByText('Pricing is shared during onboarding.').first()).toBeVisible()

  backend.pricing = { booking_fee_bdt: 150, subscription_monthly_bdt: 2000 }
  await page.reload()
  await page.getByRole('radio', { name: /Monthly subscription/ }).click()
  await expect(page.getByRole('dialog')).toContainText('2,000')
  await page.getByRole('button', { name: 'Confirm plan' }).click()

  await expect(page.getByRole('radio', { name: /Monthly subscription/ })).toBeChecked()
  await expect(page.getByRole('cell', { name: 'Subscription for November 2026' })).toBeVisible()
  await expect(page.getByRole('table')).toContainText('2,000')
})

test('an admin sets prices and records a payment', async ({ page }) => {
  const backend = await setup(page, { role: 'admin' })
  await page.goto('/admin/billing')
  const fee = page.getByLabel('Fee per completed appointment (BDT)')
  await expect(fee).toHaveValue('')

  await fee.fill('12.5')
  await fee.blur()
  await expect(page.getByText('Enter a whole number from 1 to 1,000,000.')).toBeVisible()
  await fee.fill('150')
  await page.getByRole('button', { name: 'Save prices' }).click()
  await expect.poll(() => backend.pricing.booking_fee_bdt).toBe(150)
  expect(backend.pricing.subscription_monthly_bdt).toBeNull()

  backend.charges = [
    {
      id: 'c9',
      kind: 'booking_fee',
      billing_month: null,
      amount_bdt: 150,
      status: 'owed',
      created_at: '2026-11-06T06:00:00Z',
      settled_at: null,
      doctor_id: 'd1',
      doctor_name: 'Dr. Kazi Ahmed',
    },
  ]
  await page.reload()
  await page.getByRole('button', { name: 'Mark paid' }).click()
  await page.getByRole('dialog').getByRole('button', { name: 'Mark paid' }).click()
  await expect(page.getByRole('cell', { name: 'Paid' })).toBeVisible()
  await expect(page.getByRole('button', { name: 'Mark paid' })).toHaveCount(0)
})

test('the home page says patients pay nothing and the doctor page shows no invented price', async ({ page }) => {
  await setup(page, { signedIn: false })
  await page.goto('/')
  await expect(page.getByText('Free for patients', { exact: true })).toBeAttached()
  await page.getByRole('navigation', { name: 'Footer' }).getByRole('link', { name: 'For doctors' }).click()
  await expect(page).toHaveURL(/\/for-doctors$/)
  await expect(page.getByText('Pricing is shared during onboarding.')).toHaveCount(2)
  await page.getByRole('link', { name: 'Create a doctor account' }).click()
  await expect(page).toHaveURL(/role=doctor/)
})

test('a crisis message is calm, exact, and offers no doctors', async ({ page }) => {
  await setup(page)
  await page.goto('/chat')
  await page.getByLabel('Describe your symptoms').fill('I want to end my life')
  await page.getByRole('button', { name: 'Send' }).click()

  const notice = page.getByTestId('crisis-notice')
  await expect(notice).toBeVisible()
  await expect(notice).toHaveText(new RegExp(CRISIS_REPLY.split('\n')[0]))
  await expect(notice.getByRole('link', { name: 'Call 999 now' })).toHaveAttribute('href', 'tel:999')
  await expect(page.getByTestId('emergency-notice')).toHaveCount(0)
  await expect(notice).toHaveCSS('background-color', 'rgb(255, 255, 255)')
  await expect(page.getByRole('button', { name: 'Show me doctors now' })).toHaveCount(0)
})

test('a physical emergency keeps the red alert and offers no doctors', async ({ page }) => {
  await setup(page)
  await page.goto('/chat')
  await page.getByLabel('Describe your symptoms').fill('I have chest pain')
  await page.getByRole('button', { name: 'Send' }).click()
  await expect(page.getByTestId('emergency-notice')).toBeVisible()
  await expect(page.getByTestId('crisis-notice')).toHaveCount(0)
  await expect(page.getByRole('button', { name: 'Show me doctors now' })).toHaveCount(0)
})

test('the assistant offers its own answers, and doctors can be asked for at any time', async ({ page }) => {
  const backend = await setup(page)
  backend.chips = [{ label: 'Physical' }, { label: 'Emotional' }]
  await page.goto('/chat')
  await expect(page.getByRole('button', { name: 'Show me doctors now' })).toHaveCount(0)
  await page.getByLabel('Describe your symptoms').fill('I have a broken heart')
  await page.getByRole('button', { name: 'Send' }).click()

  await expect(page.getByRole('button', { name: 'Emotional' })).toBeVisible()
  await expect(page.getByRole('button', { name: '2 to 3 days' })).toHaveCount(0)
  await page.getByRole('button', { name: 'Show me doctors now' }).click()

  await expect(page.getByRole('article', { name: 'You said' }).last()).toHaveText(/Show me doctors now/)
  await expect(page.getByTestId('recommendation').first()).toBeVisible()
  await expect(page.getByRole('button', { name: 'Show me doctors now' })).toHaveCount(0)
})

test('correcting a form error does not lose the next click', async ({ page }) => {
  await setup(page, { signedIn: false })
  await page.goto('/login')
  const email = page.getByLabel('Email')
  await email.fill('not an email')
  await email.blur()
  await expect(page.locator('[aria-invalid="true"]')).toHaveCount(1)
  await email.fill('patient@example.com')
  await expect(page.locator('[aria-invalid="true"]')).toHaveCount(0)
})

test('a directory doctor is labelled unverified and points to the hospital instead of booking', async ({ page }) => {
  await setup(page, { signedIn: false })
  await page.goto('/doctors/d5')
  await expect(page.getByRole('heading', { name: 'Dr. Nusrat Jahan' })).toBeVisible()
  await expect(page.getByText('Not yet verified')).toBeVisible()
  await expect(page.getByText(/Chikitsync has not verified this doctor/)).toBeVisible()
  await expect(page.getByTestId('contact-to-book')).toBeVisible()
  await expect(page.getByRole('radiogroup', { name: 'Choose a day' })).toHaveCount(0)
  await expect(page.getByText('Fee not listed')).toBeVisible()
  await expect(page.getByText('৳0')).toHaveCount(0)
  await expect(page.getByRole('link', { name: 'the original public listing' })).toHaveAttribute('href', /directory\.test/)
})

test('search shows which doctors are verified', async ({ page }) => {
  await setup(page, { signedIn: false })
  await page.goto('/doctors')
  const listed = page.getByRole('link', { name: /Dr. Nusrat Jahan/ })
  await expect(listed).toContainText('Not yet verified')
  await expect(listed).toContainText('Contact the hospital to book')
  await expect(page.getByRole('link', { name: /Dr. Kazi Ahmed/ })).toContainText('Verified')
})


async function choosePlace(page: Page, label: string, name: string) {
  await page.getByRole('combobox', { name: label }).click()
  await page.getByRole('option', { name, exact: true }).click()
}

test('the region sets the delivery fee and a coupon lowers the total', async ({ page }) => {
  const backend = await setup(page)
  await page.goto('/medicines/cart')
  const summary = page.locator('section').filter({ has: page.getByRole('heading', { name: 'Order summary' }) })
  // 198 taka of medicines, and no fee until the region is known
  await expect(summary).toContainText('Choose a region')
  await choosePlace(page, 'Region', 'Dhaka City')
  await expect(summary).toContainText('৳258')

  // Another region costs more and forgets the old area
  await choosePlace(page, 'Area', 'Adabor')
  await choosePlace(page, 'Region', 'Sylhet')
  await expect(page.getByLabel('City or district')).toHaveValue('')
  await expect(page.getByLabel('Area')).toHaveValue('')
  await expect(summary).toContainText('৳318')

  // Typing finds a place. Leaving the box with half a name keeps nothing
  const district = page.getByRole('combobox', { name: 'City or district' })
  await district.fill('hab')
  await district.blur()
  await expect(district).toHaveValue('')
  await district.fill('hab')
  await district.press('Enter')
  await expect(district).toHaveValue('Habiganj')

  await page.getByLabel('Coupon code').fill('NOPE')
  await page.getByRole('button', { name: 'Apply' }).click()
  await expect(page.getByText('This coupon code is not valid.')).toBeVisible()
  await page.getByLabel('Coupon code').fill('save10')
  await page.getByRole('button', { name: 'Apply' }).click()
  await expect(page.getByText('SAVE10 takes 10% off your medicines.')).toBeVisible()

  await page.getByRole('checkbox', { name: /every month/ }).click()
  await page.getByLabel('Address').fill('House 12, Road 5')
  await page.getByRole('button', { name: 'Place order, ৳298' }).click()
  await expect(page.getByText('You buy these every month.')).toBeVisible()
  expect(backend.shop.orders[0]).toMatchObject({ monthly: true, coupon_code: 'SAVE10', total_bdt: 298 })
  await page.getByRole('button', { name: 'Stop reminding me' }).click()
  await expect(page.getByText('You buy these every month.')).toHaveCount(0)
})

test('a monthly order is offered again after a month, and nothing is ordered by itself', async ({ page }) => {
  const backend = await setup(page)
  Object.assign(backend.shop.orders[0], { monthly: true, repeat_due: true, status: 'delivered' })
  backend.shop.cart = []
  await page.goto('/medicines')
  await page.getByRole('button', { name: 'Buy again' }).click()
  await expect(page).toHaveURL(/\/medicines\/cart/)
  await expect(page.getByLabel('Quantity of Napa 500 mg')).toHaveValue('15')
  expect(backend.shop.orders).toHaveLength(1)
})

test('the pharmacy sets its delivery fees and coupons', async ({ page }) => {
  const backend = await setup(page, { role: 'pharmacy' })
  await page.goto('/pharmacy/settings')
  await page.getByLabel('Delivery inside Dhaka City, in taka').fill('80')
  await page.getByRole('button', { name: 'Save', exact: true }).click()
  await expect.poll(() => backend.shop.pharmacy.delivery_fee_bdt).toBe(80)
  expect(backend.shop.pharmacy.delivery_fee_outside_bdt).toBe(120)

  await page.getByLabel('Code', { exact: true }).fill('eid20')
  await page.getByLabel('Percent off').fill('95')
  await page.getByRole('button', { name: 'Add coupon' }).click()
  await expect(page.getByText('Enter a whole number from 1 to 90.')).toBeVisible()
  await page.getByLabel('Percent off').fill('20')
  await page.getByRole('button', { name: 'Add coupon' }).click()
  await expect(page.getByText('EID20')).toBeVisible()
  await page.getByRole('button', { name: 'Remove SAVE10' }).click()
  await expect(page.getByText('SAVE10')).toHaveCount(0)
})

test('a patient orders medicines from a prescription photo', async ({ page }) => {
  const backend = await setup(page)
  backend.shop.cart = []
  await page.goto('/medicines')
  await page.getByLabel('Add prescription photo').setInputFiles({ name: 'rx.png', mimeType: 'image/png', buffer: Buffer.from('photo') })
  await expect(page).toHaveURL(/\/medicines\/prescriptions\/rx1/)

  // The exact match is chosen already. The other one waits for the patient
  await expect(page.getByRole('radio', { name: /Napa 500 mg/ })).toBeChecked()
  await expect(page.getByRole('button', { name: /Add 1 medicine to cart/ })).toBeDisabled()
  await expect(page.getByRole('radio', { name: /Zimax 200 mg/ })).toBeDisabled()
  await page.getByRole('radio', { name: /Zimax 500 mg/ }).click()
  await page.getByRole('button', { name: 'Add 2 medicines to cart' }).click()

  await expect(page).toHaveURL(/\/medicines\/cart/)
  const napa = page.getByLabel('Quantity of Napa 500 mg')
  await expect(napa).toHaveValue('15')
  await napa.fill('10')
  await napa.press('Enter')
  await expect(page.getByText('৳132').first()).toBeVisible()
  await page.getByRole('button', { name: 'Other brands of Napa 500 mg' }).click()
  await page.getByRole('button', { name: 'Use Ace 500 mg instead' }).click()
  await expect(page.getByLabel('Quantity of Ace 500 mg')).toHaveValue('10')
  await page.getByRole('button', { name: 'Remove Zimax 500 mg' }).click()
  await expect(page.getByText('Zimax 500 mg')).toHaveCount(0)

  // The order is not sent without a place and an address
  await page.getByRole('button', { name: /Place order/ }).click()
  await expect(page.getByText('Choose a region.', { exact: true })).toBeVisible()
  await expect(page.getByText('Enter the full address, so the delivery can find you.')).toBeVisible()
  await choosePlace(page, 'Region', 'Dhaka City')
  await expect(page.getByLabel('City or district')).toHaveValue('Dhaka City Corporation')
  await choosePlace(page, 'Area', 'Mirpur 13')
  await page.getByLabel('Address').fill('House 12, Road 5')
  // 13 taka of medicines and 60 to bring them
  await page.getByRole('button', { name: 'Place order, ৳73' }).click()
  await expect(page).toHaveURL(/\/medicines\/orders\//)
  await expect(page.getByText('House 12, Road 5, Mirpur 13, Dhaka City Corporation, Dhaka City')).toBeVisible()
  await expect(page.getByText('Waiting for the pharmacy')).toBeVisible()
  expect(backend.shop.orders[0].items.map((item) => [item.name, item.quantity])).toEqual([['Ace', 10]])
  expect(backend.shop.orders[0].payment_method).toBe('cash')
})

test('quick presses in the cart all count on a slow connection', async ({ page }) => {
  const backend = await setup(page)
  await page.goto('/medicines/cart')
  const quantity = page.getByLabel('Quantity of Napa 500 mg')
  await expect(quantity).toHaveValue('15')
  backend.delayMs = 400
  const more = page.getByRole('button', { name: 'One more Napa 500 mg' })
  for (let press = 0; press < 4; press += 1) {
    await more.click()
    await page.waitForTimeout(250)
  }
  await expect(quantity).toHaveValue('19')
  await expect.poll(() => backend.shop.cart.find((item) => item.id === 'm-napa')?.quantity).toBe(19)
  await expect(page.getByText('৳22.80')).toBeVisible()
  await expect(quantity).toHaveValue('19')
})

test('paying for an order online still needs the address', async ({ page }) => {
  const backend = await setup(page)
  await page.goto('/medicines/checkout')
  await expect(page).toHaveURL(/\/medicines\/cart/)
  await page.getByRole('radio', { name: /bKash or Nagad/ }).click()
  // Nobody is asked for money before the amount is known
  await expect(page.getByLabel('Your bKash number')).toHaveCount(0)
  await choosePlace(page, 'Region', 'Dhaka City')
  await page.getByLabel('Your bKash number').fill('01712345678')
  await page.getByRole('textbox', { name: 'Transaction ID' }).fill('9AB7CD21EF')
  await page.getByRole('button', { name: /Place order/ }).click()
  await expect(page.getByText('Enter the full address, so the delivery can find you.')).toBeVisible()
  expect(backend.shop.orders).toHaveLength(1)
  await page.getByLabel('Address').fill('House 12, Road 5')
  await page.getByRole('button', { name: /Place order/ }).click()
  await expect(page.getByText('The pharmacy is checking your payment')).toBeVisible()
})

test('the pharmacy checks an order and takes it to the door', async ({ page }) => {
  await setup(page, { role: 'pharmacy' })
  await page.goto('/pharmacy')
  await page.getByRole('link', { name: /Order 1001/ }).click()
  await expect(page.getByText('Added by the patient')).toHaveCount(0)
  for (const name of ['Accept order', 'Mark as packed', 'Send for delivery', /Delivered, ৳[\d,]+ collected/]) {
    await page.getByRole('button', { name }).click()
  }
  await expect(page.getByText('Delivered', { exact: true }).first()).toBeVisible()
  await expect(page.getByRole('button', { name: 'Turn down' })).toHaveCount(0)
})

test('turning an order down needs a reason', async ({ page }) => {
  const backend = await setup(page, { role: 'pharmacy' })
  await page.goto('/pharmacy/orders/o1')
  await page.getByRole('button', { name: 'Turn down' }).click()
  const dialog = page.getByRole('alertdialog').or(page.getByRole('dialog'))
  await dialog.getByRole('button', { name: 'Turn down' }).click()
  expect(backend.shop.orders[0].status).toBe('placed')
  await dialog.getByLabel('Reason').fill('The prescription is not clear')
  await dialog.getByRole('button', { name: 'Turn down' }).click()
  await expect(page.getByText('Reason: The prescription is not clear')).toBeVisible()
})
