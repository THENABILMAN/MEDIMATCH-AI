import AxeBuilder from '@axe-core/playwright'
import { expect, test, type Page } from '@playwright/test'
import { setup, trackProblems } from './support/mock-backend'
import { BANGLA_BIO } from './support/bangla'

const VIEWPORTS = [
  { name: 'mobile', width: 360, height: 800 },
  { name: 'tablet', width: 768, height: 1024 },
  { name: 'desktop', width: 1440, height: 900 },
]

type SetupOptions = NonNullable<Parameters<typeof setup>[1]>

interface Screen {
  name: string
  path: string
  options?: SetupOptions
  ready: (page: Page) => Promise<void>
  act?: (page: Page) => Promise<void>
  prepare?: (backend: Awaited<ReturnType<typeof setup>>) => void
}

/** The embroidery is sewn in the background. Waits until every piece on the page is done. */
const stitched = (page: Page) => expect(page.locator('canvas[data-stitches]:not([data-ready])')).toHaveCount(0)

const heading = (text: string | RegExp) => (page: Page) =>
  expect(page.getByRole('heading', { name: text, exact: false }).first()).toBeVisible()

/** Reveals run once on the way down, so the page is checked in its finished state. */
async function scrollThrough(page: Page) {
  const height = await page.evaluate(() => document.documentElement.scrollHeight)
  for (let top = 0; top < height; top += 400) {
    await page.evaluate((y) => window.scrollTo(0, y), top)
    await page.waitForTimeout(60)
  }
  await page.waitForTimeout(800)
}

const SCREENS: Screen[] = [
  { name: 'home', path: '/', options: { signedIn: false }, ready: heading(/Say how you feel/i), act: scrollThrough },
  { name: 'for-doctors', path: '/for-doctors', options: { signedIn: false }, ready: heading(/Reach patients/i) },
  { name: 'doctor-billing', path: '/doctor/billing', options: { role: 'doctor' }, ready: heading(/No charges yet/i) },
  { name: 'admin-billing', path: '/admin/billing', options: { role: 'admin' }, ready: heading(/No charges found/i) },
  { name: 'privacy', path: '/privacy', options: { signedIn: false }, ready: heading(/Privacy policy/i) },
  { name: 'terms', path: '/terms', options: { signedIn: false }, ready: heading(/Terms of use/i) },
  { name: 'not-found', path: '/nope', options: { signedIn: false }, ready: heading(/couldn’t find/i) },
  { name: 'sign-in', path: '/login', options: { signedIn: false }, ready: heading(/Sign In to Chikitsync/i) },
  { name: 'register', path: '/register?role=doctor', options: { signedIn: false }, ready: heading(/Create Your Account/i) },
  { name: 'chat-consent', path: '/chat', options: { consent: false }, ready: heading(/Before You Start/i) },
  { name: 'chat', path: '/chat', ready: heading(/Symptom Assistant/i), act: async (page) => {
    await expect(page.getByTestId('ai-disclaimer')).toBeVisible()
    await page.getByLabel('Describe your symptoms').fill('Headache and dizziness')
    await page.getByRole('button', { name: 'Send' }).click()
    await page.getByRole('button', { name: '2 to 3 days' }).click()
    await expect(page.getByTestId('recommendation').first()).toBeVisible()
  } },
  { name: 'chat-emergency', path: '/chat', ready: heading(/Symptom Assistant/i), act: async (page) => {
    await page.getByLabel('Describe your symptoms').fill('I have chest pain')
    await page.getByRole('button', { name: 'Send' }).click()
    await expect(page.getByTestId('emergency-notice')).toBeVisible()
  } },
  { name: 'doctor-search', path: '/doctors', ready: heading(/Dr. Kazi Ahmed/i) },
  { name: 'doctor-search-empty', path: '/doctors?city=Khulna', ready: heading(/No Doctors Match/i) },
  { name: 'doctor-detail', path: '/doctors/d1', ready: heading(/Book an Appointment/i), act: async (page) => {
    await expect(page.getByRole('radiogroup', { name: 'Choose a day' })).toBeVisible()
    await page.getByRole('radio').nth(5).click()
  } },
  { name: 'appointments', path: '/appointments', ready: heading('My Appointments'), act: async (page) => {
    await expect(page.getByText('Dr. Kazi Ahmed')).toBeVisible()
  } },
  { name: 'live-queue', path: '/appointments', prepare: (backend) => backend.startQueue(3), ready: heading('My Appointments'), act: async (page) => {
    await expect(page.getByText('3 more patients, then you')).toBeVisible()
  } },
  { name: 'appointments-empty', path: '/appointments', options: { empty: true }, ready: heading(/No Upcoming Appointments/i) },
  { name: 'account', path: '/account', ready: heading(/Your Details/i) },
  { name: 'doctor-onboarding', path: '/doctor/onboarding', options: { role: 'doctor', emptyDoctorProfile: true, doctorStatus: 'pending' }, ready: heading(/Set Up Your Profile/i) },
  { name: 'doctor-profile', path: '/doctor/profile', options: { role: 'doctor' }, ready: heading('Your Profile'), act: async (page) => {
    await expect(page.getByLabel('Neurology')).toBeVisible()
  } },
  { name: 'doctor-credentials', path: '/doctor/credentials', options: { role: 'doctor' }, ready: heading(/No Documents Yet/i) },
  { name: 'doctor-verification', path: '/doctor/verification', options: { role: 'doctor' }, ready: heading('History') },
  { name: 'doctor-availability', path: '/doctor/availability', options: { role: 'doctor' }, ready: heading(/Weekly plan/i) },
  { name: 'doctor-live-day', path: '/doctor/appointments', options: { role: 'doctor' }, prepare: (backend) => backend.startChamber(), ready: heading(/^Appointments$/i), act: async (page) => {
    await expect(page.getByTestId('serving')).toContainText('Next: serial 6, Salma Begum')
    await expect(page.getByTestId('serving')).toContainText('1 more after this patient')
  } },
  { name: 'pay-deposit', path: '/appointments/a1/pay', prepare: (backend) => {
    Object.assign(backend.appointments[0], { id: 'a1', status: 'pending_payment', deposit_bdt: 150, hold_expires_at: new Date(Date.now() + 30 * 60 * 1000).toISOString() })
  }, ready: heading(/deposit/i) },
  { name: 'doctor-appointments', path: '/doctor/appointments', options: { role: 'doctor' }, ready: heading(/^Appointments$/i), act: async (page) => {
    await expect(page.getByText('Demo Patient Karim')).toBeVisible()
  } },
  { name: 'records', path: '/records', ready: heading(/Records from your doctors/i), act: async (page) => {
    await expect(page.getByText('New', { exact: true })).toBeVisible()
  } },
  { name: 'records-empty', path: '/records', options: { empty: true }, ready: heading(/Nothing from your doctors yet/i) },
  { name: 'record', path: '/records/r1', ready: heading(/Medicines/i), act: async (page) => {
    await expect(page.getByText('Napa Extend 665 mg')).toBeVisible()
    await expect(page.getByText('Ask about screen time')).toHaveCount(0)
  } },
  { name: 'doctor-patients', path: '/doctor/patients', options: { role: 'doctor' }, ready: heading(/My patients/i), act: async (page) => {
    await expect(page.getByText('Demo Patient Karim')).toBeVisible()
  } },
  { name: 'doctor-patient', path: `/doctor/patients/${'p'}`, options: { role: 'doctor' }, ready: heading(/Visits/i) },
  { name: 'record-editor', path: '/doctor/records/new?patient=p', options: { role: 'doctor' }, ready: heading(/New record/i) },
  { name: 'record-sent', path: '/doctor/records/r1', options: { role: 'doctor' }, ready: heading(/Sent record/i), act: async (page) => {
    await expect(page.getByText('Ask about screen time at the next visit.')).toBeVisible()
  } },
  { name: 'doctor-assistants', path: '/doctor/assistants', options: { role: 'doctor' }, ready: heading('Assistants') },
  { name: 'doctor-messages', path: '/doctor/messages', options: { role: 'doctor' }, ready: heading(/Chat with Demo Patient Karim/i) },
  { name: 'assistant-today', path: '/assistant', options: { role: 'assistant' }, ready: heading(/Call order/i) },
  { name: 'assistant-days', path: '/assistant/days', options: { role: 'assistant' }, ready: heading(/Coming days/i) },
  { name: 'assistant-messages', path: '/assistant/messages', options: { role: 'assistant' }, ready: heading(/Chat with Demo Patient Karim/i) },
  { name: 'messages', path: '/messages', ready: heading(/Chamber of Dr. Tanvir Hasan/i) },
  { name: 'medicines', path: '/medicines', ready: heading('Your orders'), act: async (page) => {
    await expect(page.getByText('Order 1001')).toBeVisible()
  } },
  { name: 'medicines-empty', path: '/medicines', options: { empty: true }, ready: heading(/No orders yet/i) },
  { name: 'prescription', path: '/medicines/prescriptions/rx1', ready: heading(/Zimax/i), act: async (page) => {
    await expect(page.getByRole('img', { name: /prescription/i })).toBeVisible()
  } },
  { name: 'cart', path: '/medicines/cart', ready: heading('Checkout'), act: async (page) => {
    await expect(page.getByText('Napa 500 mg')).toBeVisible()
  } },
  { name: 'cart-empty', path: '/medicines/cart', options: { empty: true }, ready: heading(/cart is empty/i) },
  { name: 'checkout', path: '/medicines/cart', ready: heading('Checkout'), act: async (page) => {
    await page.getByLabel('Coupon code').fill('SAVE10')
    await page.getByRole('button', { name: 'Apply' }).click()
    await page.getByRole('combobox', { name: 'Region' }).click()
    await page.getByRole('option', { name: 'Dhaka City', exact: true }).click()
    await expect(page.getByRole('button', { name: /Place order, ৳/ })).toBeVisible()
  } },
  { name: 'order-on-the-way', path: '/medicines/orders/o1', prepare: (backend) => {
    Object.assign(backend.shop.orders[0], { status: 'on_the_way', accepted_at: '2026-12-12T07:00:00Z', packed_at: '2026-12-12T08:00:00Z', sent_at: '2026-12-12T09:00:00Z' })
  }, ready: heading(/Order 1001/i) },
  { name: 'order', path: '/medicines/orders/o1', ready: heading(/Order 1001/i) },
  { name: 'pharmacy-orders', path: '/pharmacy', options: { role: 'pharmacy' }, ready: heading('Lazz Pharma'), act: async (page) => {
    await expect(page.getByText('Order 1001')).toBeVisible()
  } },
  { name: 'pharmacy-order', path: '/pharmacy/orders/o1', options: { role: 'pharmacy' }, ready: heading(/Order 1001/i), act: async (page) => {
    await expect(page.getByRole('img', { name: /prescription/i })).toBeVisible()
  } },
  { name: 'pharmacy-medicines', path: '/pharmacy/medicines', options: { role: 'pharmacy' }, ready: heading('Medicines'), act: async (page) => {
    await expect(page.getByRole('table')).toBeVisible()
  } },
  { name: 'pharmacy-settings', path: '/pharmacy/settings', options: { role: 'pharmacy' }, ready: heading('Lazz Pharma'), act: async (page) => {
    await expect(page.getByLabel(/Delivery inside/)).toHaveValue('60')
  } },
  { name: 'admin-pharmacies', path: '/admin/pharmacies', options: { role: 'admin' }, ready: heading('Lazz Pharma') },
  { name: 'admin-queue', path: '/admin/queue?doctor=p1', options: { role: 'admin' }, ready: heading(/Dr. Jamil Pending/i) },
  { name: 'admin-doctors', path: '/admin/doctors', options: { role: 'admin' }, ready: heading(/^Doctors$/i), act: async (page) => {
    await expect(page.getByRole('table')).toBeVisible()
  } },
  { name: 'admin-patients', path: '/admin/patients', options: { role: 'admin' }, ready: heading('Patients'), act: async (page) => {
    await expect(page.getByRole('table')).toBeVisible()
  } },
  { name: 'admin-specialties', path: '/admin/specialties', options: { role: 'admin' }, ready: heading('Specialties'), act: async (page) => {
    await expect(page.getByRole('table')).toBeVisible()
  } },
  { name: 'admin-audit-log', path: '/admin/audit-logs', options: { role: 'admin' }, ready: heading('Audit Log'), act: async (page) => {
    await expect(page.getByRole('table')).toBeVisible()
  } },
  { name: 'dev-components', path: '/dev/components', options: { signedIn: false }, ready: heading('Components') },
]

for (const screen of SCREENS) {
  for (const viewport of VIEWPORTS) {
    test(`${screen.name} at ${viewport.name}`, async ({ page }) => {
      await page.setViewportSize({ width: viewport.width, height: viewport.height })
      const problems = trackProblems(page)
      const backend = await setup(page, screen.options)
      screen.prepare?.(backend)
      await page.goto(screen.path)
      await screen.ready(page)
      await screen.act?.(page)
      await page.evaluate(() => document.fonts.ready)
      await page.evaluate(() => window.scrollTo(0, 0))
      await stitched(page)

      const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)
      expect(overflow, 'page must not scroll sideways').toBeLessThanOrEqual(0)

      await page.screenshot({ path: `screenshots/after/${screen.name}/${viewport.name}.png`, fullPage: true, animations: 'disabled' })

      const results = await new AxeBuilder({ page }).analyze()
      const serious = results.violations
        .filter((item) => item.impact === 'serious' || item.impact === 'critical')
        .map((item) => `${item.id}: ${item.nodes.map((node) => node.target.join(' ')).join(', ')}`)
      expect(serious).toEqual([])
      expect(problems).toEqual([])
    })
  }
}

test('a long Bangla profile fits without overflow at 360px', async ({ page }) => {
  await page.setViewportSize({ width: 360, height: 800 })
  const backend = await setup(page)
  backend.doctors[0].bio = BANGLA_BIO
  backend.doctors[0].full_name = 'ডা. মোহাম্মদ আব্দুল্লাহ আল মামুন চৌধুরী'
  await page.goto('/doctors/d1')
  await expect(page.getByText(BANGLA_BIO)).toBeVisible()
  await page.evaluate(() => document.fonts.load('16px "Anek Bangla"', 'আ'))
  await page.evaluate(() => document.fonts.ready)
  const overflow = await page.evaluate(() => document.documentElement.scrollWidth - window.innerWidth)
  expect(overflow).toBeLessThanOrEqual(0)
  expect(await page.evaluate(() => document.fonts.check('16px "Anek Bangla"', 'আ'))).toBe(true)
  await page.screenshot({ path: 'screenshots/after/bangla/mobile.png', fullPage: true, animations: 'disabled' })
})
